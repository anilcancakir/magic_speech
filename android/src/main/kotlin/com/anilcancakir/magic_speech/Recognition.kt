package com.anilcancakir.magic_speech

import android.annotation.TargetApi
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.speech.RecognitionListener
import android.speech.SpeechRecognizer

/** How long a recogniser may take to get ready. */
private const val READY_WITHIN_MS = 5000L

/** How long to wait before a busy recogniser is asked again. */
private const val ASK_AGAIN_AFTER_MS = 50L

/** A recognition that ended by itself before this age was refused. */
private const val REFUSED_WITHIN_MS = 1000L

/** How many refusals in a row are enough. */
private const val MOST_REFUSALS = 3

/** What a [Recognition] reports. */
internal sealed interface Heard {
    /** The recogniser takes audio from now on. */
    data object Ready : Heard

    /** The words of the open phrase. [closes]: no later report revises them. */
    data class Words(
        val words: String,
        val closes: Boolean,
    ) : Heard

    /** A new phrase begins behind one that ended. Its words come without the old ones. */
    data object NextPhrase : Heard

    /** The loudness in the unit of `onRmsChanged`. */
    data class Loudness(
        val rmsdB: Float,
    ) : Heard

    /** The last report, with the final [words] if it brought any. */
    data class End(
        val words: String,
        val error: Int? = null,
    ) : Heard {
        /** The name of the `SpeechFailure`, null when nothing went wrong. */
        val failure: String? =
            when (error) {
                null, SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> null
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "permissionDenied"
                SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED,
                SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE,
                -> "unavailable"
                else -> "interrupted"
            }
    }
}

/**
 * One recognition, on the recogniser that Android keeps on the device.
 *
 * Each has a recogniser of its own, so a late report never counts for the next
 * one. Android calls it on the main thread and wants to be called there too.
 */
@TargetApi(Build.VERSION_CODES.S)
internal class Recognition(
    context: Context,
    private val onHeard: (Heard) -> Unit,
) : RecognitionListener {
    private val recognizer = OnDeviceRecognizers.create(context)

    private val main = Handler(Looper.getMainLooper())
    private val startedAt = SystemClock.uptimeMillis()
    private lateinit var request: Intent
    private var isReady = false
    private var isPhraseOver = false
    private var isStopped = false
    private var isOver = false

    /** How long it has been listening, in milliseconds. */
    val age: Long get() = SystemClock.uptimeMillis() - startedAt

    fun start(request: Intent) {
        this.request = request
        recognizer.setRecognitionListener(this)
        recognizer.startListening(request)

        // A recogniser that says nothing at all is as good as a lost one.
        main.postDelayed({ onError(SpeechRecognizer.ERROR_CLIENT) }, READY_WITHIN_MS)
    }

    /** Ends the audio; an [Heard.End] still follows. */
    fun stop() {
        isStopped = true
        recognizer.stopListening()
    }

    /** Gives the recogniser back. Nothing is reported after it. */
    fun destroy() {
        isOver = true
        main.removeCallbacksAndMessages(null)
        recognizer.cancel()
        OnDeviceRecognizers.giveBack(recognizer)
    }

    override fun onReadyForSpeech(params: Bundle?) {
        if (isOver) return

        isReady = true
        main.removeCallbacksAndMessages(null)
        OnDeviceRecognizers.destroyIdle()
        report(Heard.Ready)
    }

    override fun onPartialResults(results: Bundle?) = report(Heard.Words(bestOf(results), closes = false))

    override fun onSegmentResults(results: Bundle) = report(Heard.Words(bestOf(results), closes = true))

    override fun onRmsChanged(rmsdB: Float) = report(Heard.Loudness(rmsdB))

    override fun onResults(results: Bundle?) = end(Heard.End(bestOf(results)))

    override fun onEndOfSegmentedSession() = end(Heard.End(""))

    override fun onError(error: Int) {
        // The recognition before this one may take a moment to let go.
        if (error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY && !isReady && !isStopped && !isOver) {
            main.postDelayed(
                // A stop in between must not open the microphone once more.
                { if (isStopped) end(Heard.End("", error)) else recognizer.startListening(request) },
                ASK_AGAIN_AFTER_MS,
            )
            return
        }

        end(Heard.End("", error))
    }

    // Google's goes on after a short silence, and then says both of these again
    // with the final words of the phrase between them.
    override fun onEndOfSpeech() {
        isPhraseOver = true
    }

    override fun onBeginningOfSpeech() {
        if (isPhraseOver) report(Heard.NextPhrase)
        isPhraseOver = false
    }

    override fun onBufferReceived(buffer: ByteArray?) = Unit

    override fun onEvent(
        eventType: Int,
        params: Bundle?,
    ) = Unit

    private fun report(heard: Heard) {
        if (!isOver) onHeard(heard)
    }

    /** A recogniser may still send an error behind its result. */
    private fun end(end: Heard.End) {
        if (isOver) return

        isOver = true
        onHeard(end)
    }

    private fun bestOf(results: Bundle?): String =
        results
            ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
            ?.firstOrNull()
            .orEmpty()
            // Google's starts every phrase of a session but the first with a space.
            .trim()
}

/** Tells a recogniser that refuses every recognition from one that ends them. */
internal class Refusals {
    private var inARow = 0

    /**
     * Counts a recognition that ended by itself at [age], and answers whether
     * starting another one makes sense. One that [broughtWords] was no refusal.
     */
    fun allowNextAfter(
        age: Long,
        broughtWords: Boolean = false,
    ): Boolean {
        inARow = if (age < REFUSED_WITHIN_MS && !broughtWords) inARow + 1 else 0

        return inARow < MOST_REFUSALS
    }
}
