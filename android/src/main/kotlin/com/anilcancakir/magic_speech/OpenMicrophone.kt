package com.anilcancakir.magic_speech

/** The one thing that may hold the microphone: a [Listen] or a [Wake]. */
internal sealed interface OpenMicrophone {
    /** The id that each call and each report repeats. */
    val id: Long

    /** Closes the microphone; the final words or an error still follow. */
    fun stop()

    /** Gives the microphone and the recogniser back. Nothing follows. */
    fun destroy()
}
