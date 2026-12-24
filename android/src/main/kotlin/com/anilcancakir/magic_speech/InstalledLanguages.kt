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
import java.util.Locale

/** How long the recogniser may take to list its languages. */
private const val ANSWER_WITHIN_MS = 2000L

/** What the recogniser says about one language. */
internal enum class Installed {
    YES,
    NO,

    /** It does not list its languages. */
    UNTOLD,

    /** It did not answer in time, as a cold one on a busy phone. */
    LATE,
}

/**
 * Asks the on-device recogniser once which languages are installed, which it
 * can say on Android 13 and later.
 */
@TargetApi(Build.VERSION_CODES.TIRAMISU)
internal class InstalledLanguages(
    private val context: Context,
) : RecognitionSupportCallback {
    private val recognizer = OnDeviceRecognizers.create(context)
    private val main = Handler(Looper.getMainLooper())
    private val giveUp = Runnable { answer(Installed.LATE) }

    private lateinit var wanted: Locale
    private var onAnswer: ((Installed) -> Unit)? = null

    /** Answers whether [languageTag] is installed. */
    fun include(
        languageTag: String,
        onAnswer: (Installed) -> Unit,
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

        answer(
            when {
                toldNothing -> Installed.UNTOLD
                installed.any { covers(Locale.forLanguageTag(tagOf(it))) } -> Installed.YES
                else -> Installed.NO
            },
        )
    }

    override fun onError(error: Int) = answer(Installed.UNTOLD)

    private fun answer(installed: Installed) {
        val respond = onAnswer ?: return
        onAnswer = null
        main.removeCallbacks(giveUp)
        // An answer says that it is connected. Checks that follow each other
        // closely would keep every recogniser before it otherwise.
        if (installed != Installed.LATE) OnDeviceRecognizers.destroyIdle()
        OnDeviceRecognizers.giveBack(recognizer)
        respond(installed)
    }

    private fun covers(installed: Locale): Boolean =
        languageOf(installed) == languageOf(wanted) &&
            (wanted.country.isEmpty() || installed.country.isEmpty() || installed.country == wanted.country)

    /** Google's recogniser lists Mandarin as `cmn`, a locale names it `zh`. */
    private fun languageOf(locale: Locale): String = if (locale.language == "cmn") "zh" else locale.language
}
