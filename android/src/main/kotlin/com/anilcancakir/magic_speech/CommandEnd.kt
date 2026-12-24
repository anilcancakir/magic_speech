package com.anilcancakir.magic_speech

/**
 * How long after a voice its words may come. On a Mac the last word took 0.5 s
 * in the middle and 0.9 s at most.
 */
private const val WORDS_WITHIN_MS = 1000L

/**
 * Tells when a silence ended what was said in a round.
 *
 * Times are milliseconds of any clock that only goes on. The rule is that of
 * `RoundClock.swift`; change both.
 */
internal class CommandEnd(
    private val silenceMs: Long,
) {
    /** When the gate last heard a voice. */
    private var voiceAt: Long? = null

    /** When the last new word came. */
    private var wordsAt: Long? = null

    fun hearVoice(at: Long) {
        voiceAt = at
    }

    fun hearWords(at: Long) {
        wordsAt = at
    }

    fun isReached(
        answer: SilenceGate.Answer,
        now: Long,
    ): Boolean {
        val unchangedMs = wordsAt?.let { now - it } ?: 0

        return when (answer) {
            SilenceGate.Answer.Speaking -> false
            is SilenceGate.Answer.Quiet ->
                answer.seconds * 1000 >= silenceMs && (isVoiceHeard() || unchangedMs >= silenceMs)
            // The words tell what the loudness cannot.
            SilenceGate.Answer.CannotTell -> unchangedMs >= 2 * silenceMs
        }
    }

    /**
     * Whether the gate heard the voice that the words came from. One that is too
     * soft for it leaves the room quiet while they come.
     */
    private fun isVoiceHeard(): Boolean {
        val voice = voiceAt ?: return false
        val words = wordsAt ?: return true

        return words - voice < WORDS_WITHIN_MS
    }
}
