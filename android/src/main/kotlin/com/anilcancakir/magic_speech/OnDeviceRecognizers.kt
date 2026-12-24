package com.anilcancakir.magic_speech

import android.annotation.TargetApi
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.speech.SpeechRecognizer

/** How long the last recogniser stays without a next one. */
private const val DESTROY_AFTER_MS = 5000L

/**
 * Makes the recognisers and gives them back, a little late.
 *
 * Android unbinds the recognition service with the last recogniser of the app,
 * and cuts off a new one that comes at that moment
 * (`ERROR_SERVER_DISCONNECTED`). So an old one is only destroyed when the next
 * one is connected, or when there is none for a while. Call it on the main
 * thread.
 */
@TargetApi(Build.VERSION_CODES.S)
internal object OnDeviceRecognizers {
    private val main = Handler(Looper.getMainLooper())
    private val idle = mutableListOf<SpeechRecognizer>()
    private val destroyIdle = Runnable { destroyIdle() }

    /** Never `createSpeechRecognizer`, which may recognise on a server. */
    fun create(context: Context): SpeechRecognizer {
        val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
        main.removeCallbacks(destroyIdle)

        return recognizer
    }

    /** The last one made is connected, so the ones before it may go. */
    fun destroyIdle() {
        main.removeCallbacks(destroyIdle)
        idle.forEach { it.destroy() }
        idle.clear()
    }

    /** Takes [recognizer], which must have nothing left to do. */
    fun giveBack(recognizer: SpeechRecognizer) {
        idle.add(recognizer)
        main.removeCallbacks(destroyIdle)
        main.postDelayed(destroyIdle, DESTROY_AFTER_MS)
    }
}
