package com.anilcancakir.magic_speech

import android.annotation.TargetApi
import android.content.Context
import android.media.AudioFormat
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.speech.RecognizerIntent

/**
 * How long the last words may take once the audio of a round ended. Dart gives
 * up after 2.5 s.
 */
private const val LAST_WORDS_WITHIN_MS = 2000L

/** How long the end may take of a recognition that let go of its pipe. */
private const val END_WITHIN_MS = 1000L

/**
 * The age from which a waiting recognition is replaced at a quiet moment.
 * Google's was measured to hear as well after eleven minutes as at the start.
 */
private const val REPLACE_AFTER_MS = 600_000L

/** The age at which it is replaced whatever is being said. */
private const val REPLACE_BY_MS = 660_000L

/** Quiet for this long, a replay repeats no word. */
private const val QUIET_MOMENT = 1.5

/**
 * One microphone that stays open while recognitions come and go on it.
 *
 * Each recognition is a round. It reads the microphone from a pipe that
 * [AudioFeed] fills, so what is said while one ends goes to the next one.
 * Everything here runs on the main thread.
 */
@TargetApi(Build.VERSION_CODES.TIRAMISU)
internal class Wake(
    private val context: Context,
    override val id: Long,
    private val settings: SpeechSettings,
    silenceMs: Long,
    input: AudioInput,
    private val report: Report,
) : OpenMicrophone {
    /** What a wake tells. */
    interface Report {
        fun phrase(
            round: Int,
            words: String,
            closes: Boolean,
            isFinal: Boolean,
        )

        /** A share of 0..1, about ten times a second when the app draws it. */
        fun level(level: Double)

        /** The last report; [failure] is the name of a `SpeechFailure`. */
        fun end(failure: String?)
    }

    private val main = Handler(Looper.getMainLooper())

    private val feed =
        AudioFeed(
            input,
            onLevel = { decibels, seconds -> main.post { hearLevel(decibels, seconds) } },
            onFault = { pipe, fault -> main.post { hearFault(pipe, fault) } },
            onLost = { main.post { end(null) } },
        )

    private val silence = silenceMs / 1000.0
    private val gate = SilenceGate()
    private val meter = LevelMeter()
    private val refusals = Refusals()

    private var round: Round? = null
    private var rounds = 0

    /** Whether a phrase lit, and what is said now is the command. */
    private var isCommand = false
    private var isStopped = false
    private var isOver = false

    /** Throws when the first recognition does not open. */
    fun start() {
        feed.open()
        check(tryOpenRound(replay = false)) { "The recogniser did not open." }
    }

    /** From now on a silence ends the round, or no longer. */
    fun command(isOn: Boolean) {
        isCommand = isOn
    }

    /** Ends the round now; its final words still follow. */
    fun finishRound() {
        round?.finish()
    }

    /** Closes the microphone; the final words and the end still follow. */
    override fun stop() {
        isStopped = true
        feed.close()
        finishRound()
    }

    override fun destroy() {
        isOver = true
        main.removeCallbacksAndMessages(null)
        feed.close()
        round?.destroy()
        round = null
    }

    private fun end(failure: String?) {
        // Something may have been posted before the microphone closed. Once the
        // app closed it, only the last words are awaited.
        if (isOver || isStopped) return

        report.end(failure)
    }

    // ---------------------------------------------------------------------------
    // Rounds
    // ---------------------------------------------------------------------------

    /**
     * Opens the next round and answers whether it could. A pipe and a recogniser
     * fail in many ways, which are all the same to the app.
     */
    private fun tryOpenRound(replay: Boolean): Boolean =
        try {
            val opened = Round(++rounds)
            round = opened
            opened.start(replay)
            true
        } catch (_: Exception) {
            false
        }

    /**
     * Ends [ended] with its final [words]. The next round is open before they
     * are reported.
     */
    private fun conclude(
        ended: Round,
        words: String,
    ) {
        ended.destroy()
        round = null

        val goesOn =
            !isStopped &&
                (ended.isFinishing || refusals.allowNextAfter(ended.age)) &&
                tryOpenRound(replay = false)

        report.phrase(ended.number, words.ifEmpty { ended.open }, closes = true, isFinal = true)
        if (!goesOn) report.end(if (isStopped) null else "interrupted")
    }

    /**
     * Puts a fresh recognition in the place of [old], which reports nothing
     * more. The overlap keeps a phrase whole that is being said just now.
     */
    private fun replace(old: Round) {
        old.destroy()
        if (!tryOpenRound(replay = true)) end("interrupted")
    }

    // ---------------------------------------------------------------------------
    // What the microphone tells
    // ---------------------------------------------------------------------------

    private fun hearLevel(
        decibels: Double,
        seconds: Double,
    ) {
        if (isOver) return

        gate.add(decibels, seconds)
        val stretch = meter.add(decibels, seconds)
        if (stretch != null && settings.levels) report.level(LevelMeter.shareOf(stretch.decibels))

        val round = round ?: return
        if (gate.answer == SilenceGate.Answer.Speaking) round.isSpoken = true
        when {
            round.isFinishing -> Unit
            isCommand -> if (isSaid(round)) round.finish()
            isDue(round) -> replace(round)
        }
    }

    /** Whether something was said in [round] and a silence came after it. */
    private fun isSaid(round: Round): Boolean =
        when (val answer = gate.answer) {
            SilenceGate.Answer.Speaking -> false
            is SilenceGate.Answer.Quiet ->
                (round.isSpoken || round.wordsAt != null) && answer.seconds >= silence
            // The words tell what the loudness cannot.
            SilenceGate.Answer.CannotTell ->
                round.wordsAt?.let { SystemClock.uptimeMillis() - it >= 2000 * silence } ?: false
        }

    private fun isDue(round: Round): Boolean {
        val quiet = gate.answer as? SilenceGate.Answer.Quiet

        return round.age >= REPLACE_BY_MS ||
            (round.age >= REPLACE_AFTER_MS && quiet != null && quiet.seconds >= QUIET_MOMENT)
    }

    private fun hearFault(
        pipe: ParcelFileDescriptor,
        fault: PipeFault,
    ) {
        val round = round?.takeIf { it.writeEnd === pipe } ?: return

        when (fault) {
            // Its end or its error is on the way, and says more.
            PipeFault.BROKEN -> round.expectWithin(END_WITHIN_MS)
            PipeFault.IGNORED -> {
                isPipeIgnored = true
                end("unavailable")
            }
            PipeFault.STALLED -> end("interrupted")
        }
    }

    /** One recognition, and the pipe it hears the microphone from. */
    private inner class Round(
        val number: Int,
    ) {
        private val recognition = Recognition(context) { hear(it) }
        private val pipe = ParcelFileDescriptor.createPipe()

        /** What is awaited did not come. */
        private val overdue = Runnable { if (isFinishing) conclude(this, "") else end("interrupted") }

        val writeEnd: ParcelFileDescriptor get() = pipe[1]

        val age: Long get() = recognition.age

        /** The words of the phrase that is not closed yet. */
        var open = ""
            private set

        /** When the last new word came. */
        var wordsAt: Long? = null
            private set

        /** Whether the loudness told a voice. */
        var isSpoken = false

        /** Whether the audio has ended and only the last words are awaited. */
        var isFinishing = false
            private set

        fun start(replay: Boolean) {
            feed.start(writeEnd, replay)
            recognition.start(
                settings
                    .makeRequest()
                    .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, pipe[0])
                    .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
                    .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
                    .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, SAMPLE_RATE)
                    .putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE),
            )
        }

        fun finish() {
            if (isFinishing) return

            isFinishing = true
            feed.finish()
            expectWithin(LAST_WORDS_WITHIN_MS)
        }

        fun expectWithin(delayMs: Long) {
            main.removeCallbacks(overdue)
            main.postDelayed(overdue, delayMs)
        }

        /** The feed closes the write end, together with what is left in it. */
        fun destroy() {
            main.removeCallbacks(overdue)
            recognition.destroy()
            pipe[0].close()
        }

        private fun hear(heard: Heard) {
            when (heard) {
                Heard.Ready -> getReady()
                is Heard.Words -> hearWords(heard)
                // The words say which phrase they close, and the feed measures.
                Heard.NextPhrase, is Heard.Loudness -> Unit
                is Heard.End ->
                    // A recogniser whose audio ended may close with an error,
                    // which takes nothing away from the words before it.
                    if (heard.failure == null || isFinishing) {
                        conclude(this, heard.words)
                    } else {
                        end(heard.failure)
                    }
            }
        }

        private fun getReady() {
            // It has its own copy by now, and this one would hide that it let
            // go of it.
            pipe[0].close()
            feed.expectReads()
        }

        private fun hearWords(heard: Heard.Words) {
            // The recogniser closes the silence behind a phrase as well.
            if (heard.words.isEmpty() && open.isEmpty()) return

            if (heard.words.isNotEmpty() && heard.words != open) wordsAt = SystemClock.uptimeMillis()
            open = if (heard.closes) "" else heard.words
            report.phrase(number, heard.words, heard.closes, isFinal = false)
        }
    }

    companion object {
        /**
         * Whether a recogniser of this process left its pipe alone. It would do
         * so again, and may have opened a microphone of its own instead.
         */
        var isPipeIgnored = false
            private set
    }
}
