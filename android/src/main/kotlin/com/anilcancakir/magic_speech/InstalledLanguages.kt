package com.anilcancakir.magic_speech

import android.annotation.TargetApi
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import java.util.Locale

/** How long the recogniser may take to list its languages. */
private const val ANSWER_WITHIN_MS = 2000L

/**
 * Asks the on-device recogniser once which languages are installed, which it
 * can say on Android 13 and later.
 */
@TargetApi(Build.VERSION_CODES.TIRAMISU)
internal class InstalledLanguages(
    private val context: Context,
) : RecognitionSupportCallback {
    private val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
    private val main = Handler(Looper.getMainLooper())
    private val giveUp = Runnable { answer(true) }

    private lateinit var wanted: Locale
    private var onAnswer: ((Boolean) -> Unit)? = null

    /**
     * Answers whether [languageTag] is installed, or true when the recogniser
     * does not tell: the phone has one, and the listen finds out the rest.
     */
    fun include(
        languageTag: String,
        onAnswer: (Boolean) -> Unit,
    ) {
        wanted = Locale.forLanguageTag(languageTag)
        this.onAnswer = onAnswer

        // Without a language: the answer lists them all.
        recognizer.checkRecognitionSupport(
            Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH),
            context.mainExecutor,
            this,
        )
        main.postDelayed(giveUp, ANSWER_WITHIN_MS)
    }

    override fun onSupportResult(support: RecognitionSupport) {
        val installed = support.installedOnDeviceLanguages
        val toldNothing =
            installed.isEmpty() &&
                support.supportedOnDeviceLanguages.isEmpty() &&
                support.pendingOnDeviceLanguages.isEmpty()

        answer(toldNothing || installed.any { covers(Locale.forLanguageTag(it.replace('_', '-'))) })
    }

    override fun onError(error: Int) = answer(true)

    private fun answer(isInstalled: Boolean) {
        val respond = onAnswer ?: return
        onAnswer = null
        main.removeCallbacks(giveUp)
        recognizer.destroy()
        respond(isInstalled)
    }

    private fun covers(installed: Locale): Boolean =
        languageOf(installed) == languageOf(wanted) &&
            (wanted.country.isEmpty() || installed.country.isEmpty() || installed.country == wanted.country)

    /** Google's recogniser lists Mandarin as `cmn`, a locale names it `zh`. */
    private fun languageOf(locale: Locale): String = if (locale.language == "cmn") "zh" else locale.language
}
