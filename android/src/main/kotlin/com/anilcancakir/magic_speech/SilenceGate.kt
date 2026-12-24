package com.anilcancakir.magic_speech

/** No room counts as quieter than this, or a breath in a silent one would be a voice. */
private const val STILL_ROOM = -60.0

/** How far a voice stands above the room, in dB. */
private const val MARGIN = 8.0

/** The room above which a voice may hide in it. */
private const val LOUD_ROOM = -45.0

/**
 * What the loudest moment must have above a loud room, in dB, before the gate
 * trusts that a voice stands out there.
 */
private const val CONTRAST = 14.0

/**
 * Long enough to hold a dip between two words, short enough to accept a fan
 * that starts as part of the room.
 */
private const val ROOM_WINDOW = 4.0

/** How long a voice proves that one can be told from the room. */
private const val VOICE_WINDOW = 10.0

/**
 * Tells a voice from the room by loudness alone.
 *
 * It compares each moment with the quietest one of the last seconds, so it
 * adapts to the room and to the microphone. The rule and its numbers are those
 * of `SilenceGate.swift`; change both.
 */
internal class SilenceGate {
    sealed interface Answer {
        data object Speaking : Answer

        data class Quiet(
            val seconds: Double,
        ) : Answer

        /** The room is loud, and nothing in it stood out lately. */
        data object CannotTell : Answer
    }

    var answer: Answer = Answer.CannotTell
        private set

    private val meter = LevelMeter()

    /** The last stretches, the newest last, as far back as [VOICE_WINDOW]. */
    private val heard = ArrayDeque<Stretch>()
    private var quietFor = 0.0

    /** Adds one buffer by its RMS in dBFS. */
    fun add(
        decibels: Double,
        seconds: Double,
    ) {
        val stretch = meter.add(decibels, seconds) ?: return

        heard.addLast(Stretch(stretch.decibels.coerceAtLeast(STILL_ROOM), stretch.seconds))
        forget()

        val room = quietestOfRoom()
        val loudest = heard.maxOf { it.decibels }
        val isSpeaking = stretch.decibels > room + MARGIN
        quietFor = if (isSpeaking) 0.0 else quietFor + stretch.seconds

        answer =
            when {
                room > LOUD_ROOM && loudest < room + CONTRAST -> Answer.CannotTell
                isSpeaking -> Answer.Speaking
                else -> Answer.Quiet(quietFor)
            }
    }

    private fun forget() {
        var length = heard.sumOf { it.seconds }
        while (length - heard.first().seconds >= VOICE_WINDOW) {
            length -= heard.removeFirst().seconds
        }
    }

    private fun quietestOfRoom(): Double {
        var length = 0.0

        return heard
            .asReversed()
            .takeWhile { stretch -> (length < ROOM_WINDOW).also { length += stretch.seconds } }
            .minOf { it.decibels }
    }
}
