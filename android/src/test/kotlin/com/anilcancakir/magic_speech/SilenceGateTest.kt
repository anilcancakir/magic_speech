package com.anilcancakir.magic_speech

import com.anilcancakir.magic_speech.SilenceGate.Answer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

/** The cases of `test/darwin/levels/main.swift`, so that both halves hear the same silence. */
class SilenceGateTest {
    /**
     * Levels of 100 ms each, as a voice at arm's length makes them: loud vowels,
     * and the dips of a stop consonant.
     */
    private val sentence =
        listOf(-20, -17, -24, -31, -18, -16, -27, -22, -19, -34, -21, -18, -25, -20, -26).map { it.toDouble() }

    /** A gate that heard every level of [heard], cut into buffers of [buffer] seconds. */
    private fun gate(
        heard: List<Double>,
        buffer: Double = 0.1,
    ): SilenceGate {
        val gate = SilenceGate()
        val buffers = (heard.size * 0.1 / buffer).roundToInt()
        repeat(buffers) { gate.add(heard[((it + 0.5) * buffer / 0.1).toInt()], buffer) }

        return gate
    }

    /** A room, which is never perfectly even. */
    private fun quiet(
        level: Double,
        tenths: Int,
    ): List<Double> = List(tenths) { level + if (it % 2 == 0) 1 else -1 }

    private fun quietFor(gate: SilenceGate): Double = (gate.answer as? Answer.Quiet)?.seconds ?: -1.0

    @Test
    fun `without a sound there is no answer`() = assertEquals(Answer.CannotTell, SilenceGate().answer)

    @Test
    fun `a voice is told from a silent, a quiet and a noisy room`() {
        for (level in listOf(-100.0, -58.0, -37.0)) {
            val voice = quiet(level, 10) + sentence

            assertEquals(Answer.Speaking, gate(voice).answer)
            assertEquals(0.7, quietFor(gate(voice + quiet(level, 7))), 0.01)
            assertEquals(Answer.Speaking, gate(voice + quiet(level, 7) + sentence.take(3)).answer)
        }
    }

    @Test
    fun `a quiet room before any voice is quiet`() = assertTrue(quietFor(gate(quiet(-58.0, 20))) > 1.9)

    @Test
    fun `a short sound starts the quiet anew`() {
        val knocked = gate(quiet(-58.0, 10) + -30.0 + quiet(-58.0, 3))

        assertEquals(0.3, quietFor(knocked), 0.01)
    }

    @Test
    fun `buffers of any size measure the same quiet`() {
        for (buffer in listOf(0.02, 0.1, 0.4)) {
            val after = gate(quiet(-50.0, 12) + sentence + -24.0 + quiet(-50.0, 12), buffer)

            assertTrue("$buffer: ${after.answer}", abs(quietFor(after) - 1.2) <= max(0.1, buffer) + 0.01)
        }
    }

    @Test
    fun `twelve seconds without a breath hold no silence`() {
        val gate = SilenceGate()
        var longest = 0.0
        for (level in quiet(-50.0, 10) + List(8) { sentence }.flatten()) {
            gate.add(level, 0.1)
            if (level > -45) longest = max(longest, quietFor(gate))
        }

        assertTrue("$longest", longest < 0.35)
    }

    @Test
    fun `a fan that starts is not a voice for long`() =
        assertNotEquals(Answer.Speaking, gate(sentence + quiet(-58.0, 20) + quiet(-38.0, 60)).answer)

    @Test
    fun `a voice hardly above a loud room gives no answer`() =
        assertEquals(Answer.CannotTell, gate(quiet(-24.0, 30) + listOf(-20.0, -19.0, -22.0, -21.0)).answer)

    @Test
    fun `a voice before any quiet gives no answer`() = assertEquals(Answer.CannotTell, gate(sentence.take(2)).answer)
}
