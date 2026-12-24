package com.anilcancakir.magic_speech

import kotlin.math.log10
import kotlin.math.pow

/** The shortest stretch in seconds, two reads of the microphone. */
private const val SHORTEST_STRETCH = 0.08

/** The loudness of a moment: its RMS in dBFS and how long it lasted. */
internal class Stretch(
    val decibels: Double,
    val seconds: Double,
)

/**
 * Joins the levels of short buffers into even stretches of about 0.1 s.
 *
 * A single buffer of 20 ms swings too much to be drawn or compared, and one of
 * 100 ms and more is a stretch alone.
 */
internal class LevelMeter {
    private var energy = 0.0
    private var length = 0.0

    /** Adds one buffer by its RMS in dBFS, and answers the stretch it completes. */
    fun add(
        decibels: Double,
        seconds: Double,
    ): Stretch? {
        energy += 10.0.pow(decibels / 10) * seconds
        length += seconds
        if (length < SHORTEST_STRETCH) return null

        val stretch = Stretch(10 * log10(energy / length), length)
        energy = 0.0
        length = 0.0

        return stretch
    }

    companion object {
        /**
         * [decibels] as the 0..1 an app draws: a still room is about 0, and a
         * voice at arm's length fills the upper half.
         */
        fun shareOf(decibels: Double): Double = ((decibels + 60) / 50).coerceIn(0.0, 1.0)
    }
}

/** The RMS in dBFS of the first [length] bytes of [pcm], 16 bit little endian. */
internal fun decibelsOf(
    pcm: ByteArray,
    length: Int,
): Double {
    var energy = 0.0
    for (index in 0 until length - 1 step 2) {
        val sample = ((pcm[index + 1].toInt() shl 8) or (pcm[index].toInt() and 0xFF)) / 32768.0
        energy += sample * sample
    }

    return 10 * log10(energy / (length / 2))
}
