package com.anilcancakir.magic_speech

import android.annotation.TargetApi
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.speech.RecognizerIntent

/** A little less than the tenth of a second between two levels. */
private const val LEVEL_EVERY_MS = 90L

/** `onRmsChanged` runs from about -2 to 10. */
private const val LOWEST_RMS = -2.0
private const val RMS_RANGE = 12.0

/**
 * One listen, on the microphone that the recogniser opens itself.
 *
 * Android ends a recognition at a silence of its own choice. Unless a silence
 * may end the listen, the next recognition starts then, and the words of all of
 * them are reported as one text. What is said in the short gap is lost.
 */
@TargetApi(Build.VERSION_CODES.S)
internal class Listen(
    private val context: Context,
    override val id: Long,
    private val settings: SpeechSettings,
    private val endOnSilence: Boolean,
    private val pauseFor: Int,
    private val report: Report,
) : OpenMicrophone {
    /** What a listen tells. */
    interface Report {
        /** The microphone is open. */
        fun open()

        fun words(
            words: String,
            isFinal: Boolean,
        )

        /** A share of 0..1, about ten times a second when the app draws it. */
        fun level(level: Double)

        /** The last report; [failure] is the name of a `SpeechFailure`. */
        fun end(failure: String?)
    }

    private val main = Handler(Looper.getMainLooper())
    private val words = JoinedWords()
    private val refusals = Refusals()

    private var recognition: Recognition? = null

    /** Whether a recognition ended and the listen went on. */
    private var isJoined = false
    private var isStopped = false
    private var levelAt = 0L

    /** Since the last level. Google's reports the lowest one after each. */
    private var loudest = LOWEST_RMS

    /**
     * Opens the microphone for at most [listenFor] milliseconds, whoever is
     * left to close it.
     */
    fun start(listenFor: Long) {
        recognise()
        main.postDelayed({ stop() }, listenFor)
    }

    override fun stop() {
        // Dart and the deadline may both ask, and a second stop is an error.
        if (isStopped) return

        isStopped = true
        recognition?.stop()
    }

    override fun destroy() {
        main.removeCallbacksAndMessages(null)
        recognition?.destroy()
    }

    private fun recognise() {
        recognition =
            Recognition(context) { hear(it) }.also {
                it.start(
                    settings
                        .makeRequest()
                        .putExtra(
                            RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS,
                            pauseFor,
                        ),
                )
            }
    }

    private fun hear(heard: Heard) {
        when (heard) {
            Heard.Ready -> report.open()
            is Heard.Words -> {
                words.hear(heard.words)
                report.words(words.text, isFinal = false)
            }
            Heard.NextPhrase -> words.keep()
            is Heard.Loudness -> hearLoudness(heard.rmsdB)
            is Heard.End -> hearEnd(heard)
        }
    }

    private fun hearEnd(end: Heard.End) {
        words.hear(end.words)

        val mayGoOn = !endOnSilence && !isStopped && end.failure == null
        when {
            mayGoOn && refusals.allowNextAfter(recognition!!.age, end.words.isNotEmpty()) -> goOn()
            // An error behind a stop, or in a later recognition, takes nothing
            // away from the words before it.
            end.error == null || ((isStopped || isJoined) && words.text.isNotEmpty()) ->
                report.words(words.text, isFinal = true)
            else -> report.end(end.failure)
        }
    }

    private fun goOn() {
        words.keep()
        isJoined = true
        recognition?.destroy()
        report.words(words.text, isFinal = false)
        recognise()
    }

    private fun hearLoudness(rmsdB: Float) {
        loudest = maxOf(loudest, rmsdB.toDouble())

        val now = SystemClock.uptimeMillis()
        if (!settings.levels || now - levelAt < LEVEL_EVERY_MS) return

        report.level(((loudest - LOWEST_RMS) / RMS_RANGE).coerceIn(0.0, 1.0))
        levelAt = now
        loudest = LOWEST_RMS
    }
}
