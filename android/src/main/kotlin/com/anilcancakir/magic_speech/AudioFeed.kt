package com.anilcancakir.magic_speech

import android.annotation.TargetApi
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.Process
import android.os.SystemClock
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import java.io.FileInputStream
import kotlin.concurrent.thread

/** One read of the microphone, 40 ms. */
private const val READ_BYTES = BYTES_PER_SECOND / 25

/** How much audio waits for the next recognition: longer than one takes to end. */
private const val KEPT_BYTES = 8 * BYTES_PER_SECOND

/** How much of what was heard already a replay gives again. */
private const val REPLAYED_BYTES = 3 * BYTES_PER_SECOND / 2

/**
 * How long a recogniser may leave audio untouched. A cold one says it is ready
 * and may still load its model for seconds; the audio waits meanwhile.
 */
private const val READ_WITHIN_MS = 6000L

/** Why a pipe no longer takes audio. */
internal enum class PipeFault {
    /** The recogniser closed its end. */
    BROKEN,

    /** The recogniser said it was ready and never read any audio. */
    IGNORED,

    /** The recogniser read audio before, and stopped. */
    STALLED,
}

/**
 * Hands the audio of one input to the pipe of one recognition after the other.
 *
 * Its thread owns the input and is the only one that waits for it; no pipe is
 * ever waited for, so a slow recogniser costs no audio. The callbacks run on
 * that thread, the methods are called on the main one.
 */
@TargetApi(Build.VERSION_CODES.TIRAMISU)
internal class AudioFeed(
    private val input: AudioInput,
    private val onLevel: (decibels: Double, seconds: Double) -> Unit,
    private val onFault: (pipe: ParcelFileDescriptor, fault: PipeFault) -> Unit,
    private val onLost: () -> Unit,
) {
    @Volatile
    private var isClosed = false

    /** Whether the thread still holds the input. */
    private var isOpen = false

    /** The last audio; the byte n of the input is at n modulo its size. */
    private val ring = ByteArray(KEPT_BYTES)

    /** The bytes taken from the input so far. */
    private var taken = 0L

    /** The first byte that no pipe has got yet. */
    private var next = 0L

    private var pipe: Pipe? = null

    fun open() {
        isOpen = true
        thread(name = "magic_speech.audio") { run() }
    }

    /**
     * Gives the audio to [end], the write end of a pipe, from the first byte on
     * that the recognition before it did not read, or with [replay] from 1.5 s
     * ago on. What it missed comes in one piece.
     */
    @Synchronized
    fun start(
        end: ParcelFileDescriptor,
        replay: Boolean,
    ) {
        leavePipe()
        if (replay) next = minOf(next, taken - REPLAYED_BYTES)
        next = maxOf(next, taken - KEPT_BYTES, 0)

        pipe = Pipe(end)
        pour()
    }

    /** The recogniser is ready, so from now on it has to read. */
    @Synchronized
    fun expectReads() {
        pipe?.expectReads()
    }

    /** Ends the audio of the current pipe. What follows waits for the next one. */
    @Synchronized
    fun finish() {
        pipe?.end?.close()
        pipe = null
    }

    /** Gives the microphone back, and ends the audio of the current pipe. */
    @Synchronized
    fun close() {
        isClosed = true
        // The thread sees it and releases the input.
        if (isOpen) input.stop()
        finish()
    }

    private fun run() {
        Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)

        val buffer = ByteArray(READ_BYTES)
        while (!isClosed) {
            val length = input.read(buffer)
            if (length <= 0) break

            take(buffer, length)
            onLevel(decibelsOf(buffer, length), length.toDouble() / BYTES_PER_SECOND)
        }
        release()

        if (!isClosed) onLost()
    }

    @Synchronized
    private fun release() {
        isOpen = false
        input.release()
    }

    @Synchronized
    private fun take(
        buffer: ByteArray,
        length: Int,
    ) {
        val at = (taken % KEPT_BYTES).toInt()
        val tail = minOf(length, KEPT_BYTES - at)
        buffer.copyInto(ring, at, 0, tail)
        buffer.copyInto(ring, 0, tail, length)
        taken += length
        next = maxOf(next, taken - KEPT_BYTES)

        pour()
    }

    /** Writes as much as the pipe takes now; the rest waits for the next read. */
    private fun pour() {
        val pipe = pipe ?: return
        try {
            while (next < taken) {
                val at = (next % KEPT_BYTES).toInt()
                val length = minOf(taken - next, (KEPT_BYTES - at).toLong()).toInt()
                next += pipe.write(ring, at, length)
            }
        } catch (error: ErrnoException) {
            if (error.errno != OsConstants.EAGAIN) return giveUp(pipe, PipeFault.BROKEN)
        }
        if (pipe.isLeftAlone()) {
            giveUp(pipe, if (pipe.wasRead) PipeFault.STALLED else PipeFault.IGNORED)
        }
    }

    private fun giveUp(
        pipe: Pipe,
        fault: PipeFault,
    ) {
        leavePipe()
        onFault(pipe.end, fault)
    }

    /** Closes the current pipe and takes back what nobody read from it. */
    private fun leavePipe() {
        val pipe = pipe ?: return

        next -= pipe.unread()
        // A sample is two bytes, and the reader may have stopped between them.
        next -= next % 2
        pipe.end.close()
        this.pipe = null
    }
}

/** The write end of the pipe of one recognition. */
@TargetApi(Build.VERSION_CODES.TIRAMISU)
private class Pipe(
    val end: ParcelFileDescriptor,
) {
    /** Only asks how much is in the pipe, which either end can tell. */
    private val content = FileInputStream(end.fileDescriptor)

    private var written = 0L

    /** What the recogniser has read, and since when it has read no more. */
    private var read = 0L
    private var idleSince: Long? = null

    init {
        Os.fcntlInt(end.fileDescriptor, OsConstants.F_SETFL, OsConstants.O_NONBLOCK)
    }

    fun write(
        bytes: ByteArray,
        from: Int,
        length: Int,
    ): Int = Os.write(end.fileDescriptor, bytes, from, length).also { written += it }

    fun unread(): Int = content.available()

    fun expectReads() {
        idleSince = SystemClock.uptimeMillis()
    }

    val wasRead: Boolean get() = read > 0

    fun isLeftAlone(): Boolean {
        val since = idleSince ?: return false
        val now = SystemClock.uptimeMillis()
        val unread = unread()
        if (unread == 0 || written - unread > read) {
            read = written - unread
            idleSince = now
            return false
        }

        return now - since > READ_WITHIN_MS
    }
}
