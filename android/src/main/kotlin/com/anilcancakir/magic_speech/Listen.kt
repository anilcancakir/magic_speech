package com.anilcancakir.magic_speech

import android.annotation.TargetApi
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer

/**
 * One open microphone, on the recogniser that Android keeps on the device.
 *
 * Android calls it on the main thread and wants to be called there too, which
 * is where the plugin's channel runs.
 */
@TargetApi(Build.VERSION_CODES.S)
internal class Listen(
    context: Context,
    val id: Int,
    private val onWords: (words: String, isFinal: Boolean) -> Unit,
    private val onEnd: (failure: String?) -> Unit,
) : RecognitionListener {
    /** Never `createSpeechRecognizer`, which may recognise on a server. */
    private val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)

    fun start(
        languageTag: String,
        pauseFor: Int,
    ) {
        recognizer.setRecognitionListener(this)
        recognizer.startListening(
            Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                ).putExtra(RecognizerIntent.EXTRA_LANGUAGE, languageTag)
                .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                .putExtra(
                    RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS,
                    pauseFor,
                ),
        )
    }

    /** Closes the microphone; the final words or an error still follow. */
    fun stop() = recognizer.stopListening()

    /** Gives the microphone and the recogniser back. */
    fun destroy() = recognizer.destroy()

    override fun onPartialResults(results: Bundle?) = onWords(bestOf(results), false)

    override fun onResults(results: Bundle?) = onWords(bestOf(results), true)

    override fun onError(error: Int) =
        onEnd(
            when (error) {
                SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> null
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "permissionDenied"
                else -> "unavailable"
            },
        )

    override fun onReadyForSpeech(params: Bundle?) = Unit

    override fun onBeginningOfSpeech() = Unit

    override fun onRmsChanged(rmsdB: Float) = Unit

    override fun onBufferReceived(buffer: ByteArray?) = Unit

    override fun onEndOfSpeech() = Unit

    override fun onEvent(
        eventType: Int,
        params: Bundle?,
    ) = Unit

    private fun bestOf(results: Bundle?): String =
        results
            ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
            ?.firstOrNull()
            .orEmpty()
}
