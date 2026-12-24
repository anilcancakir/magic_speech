package com.anilcancakir.magic_speech

import android.content.Intent
import android.os.Build
import android.speech.RecognizerIntent
import io.flutter.plugin.common.MethodCall

/**
 * What the app chose for a listen or a wake, as the channel brings it.
 *
 * `task`, `otherAudio`, `bluetooth` and `haptics` are left out: Android's
 * recogniser has no such settings.
 */
internal class SpeechSettings(
    call: MethodCall,
) {
    /** Whether the app draws the loudness. */
    val levels: Boolean = call.argument("levels")!!

    private val languageTag = tagOf(call.argument("localeId")!!)
    private val punctuation: Boolean = call.argument("punctuation")!!
    private val maskOffensiveWords: Boolean? = call.argument("maskOffensiveWords")

    /** What the recogniser is told to expect: the phrases of a wake come first. */
    private val hints: List<String> =
        call.argument<List<String>>("phrases").orEmpty() + call.argument<List<String>>("hints")!!

    /** The request for one recognition, the same for every one of a listen. */
    fun makeRequest(): Intent {
        val request =
            Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                ).putExtra(RecognizerIntent.EXTRA_LANGUAGE, languageTag)
                .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return request

        if (hints.isNotEmpty()) {
            request.putStringArrayListExtra(RecognizerIntent.EXTRA_BIASING_STRINGS, ArrayList(hints))
        }
        if (punctuation) {
            request.putExtra(
                RecognizerIntent.EXTRA_ENABLE_FORMATTING,
                RecognizerIntent.FORMATTING_OPTIMIZE_LATENCY,
            )
        }
        // Left out, the recogniser keeps its own default.
        maskOffensiveWords?.let { request.putExtra(RecognizerIntent.EXTRA_MASK_OFFENSIVE_WORDS, it) }

        return request
    }
}

/** `tr_TR` as Android names it. */
internal fun tagOf(localeId: String): String = localeId.replace('_', '-')
