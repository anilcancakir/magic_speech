package com.anilcancakir.magic_speech

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CommandEndTest {
    private val end = CommandEnd(silenceMs = 700)

    private fun quiet(seconds: Double) = SilenceGate.Answer.Quiet(seconds)

    @Test
    fun `a silence after a voice ends it, whether or not its words came`() {
        assertFalse("nothing was said yet", end.isReached(quiet(5.0), now = 5000))

        end.hearVoice(at = 6000)
        assertFalse(end.isReached(SilenceGate.Answer.Speaking, now = 6000))
        assertFalse(end.isReached(quiet(0.6), now = 6600))
        assertTrue(end.isReached(quiet(0.7), now = 6700))
    }

    @Test
    fun `words that lag behind a voice do not hold it back`() {
        end.hearVoice(at = 1000)
        end.hearWords(at = 1600)

        assertTrue(end.isReached(quiet(0.7), now = 1700))
    }

    @Test
    fun `a voice too soft for the gate ends with its words`() {
        end.hearVoice(at = 1000)
        end.hearWords(at = 5000)

        assertFalse("the gate missed this voice", end.isReached(quiet(4.0), now = 5100))
        end.hearWords(at = 5500)
        assertFalse(end.isReached(quiet(5.8), now = 6800))
        assertTrue(end.isReached(quiet(5.9), now = 6900))
    }

    @Test
    fun `without any silence it still waits for a word`() {
        val atOnce = CommandEnd(silenceMs = 0)

        assertFalse(atOnce.isReached(quiet(3.0), now = 3000))
        assertFalse(atOnce.isReached(SilenceGate.Answer.CannotTell, now = 3000))
    }

    @Test
    fun `in a loud room only the words tell`() {
        end.hearVoice(at = 1000)
        assertFalse(end.isReached(SilenceGate.Answer.CannotTell, now = 9000))

        end.hearWords(at = 9000)
        assertFalse(end.isReached(SilenceGate.Answer.CannotTell, now = 10_300))
        assertTrue(end.isReached(SilenceGate.Answer.CannotTell, now = 10_400))
    }
}
