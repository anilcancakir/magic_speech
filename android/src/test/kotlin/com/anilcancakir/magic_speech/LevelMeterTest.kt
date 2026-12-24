package com.anilcancakir.magic_speech

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.sin

class LevelMeterTest {
    @Test
    fun `an app draws a still room as 0 and full scale as 1`() {
        assertEquals(0.0, LevelMeter.shareOf(Double.NEGATIVE_INFINITY), 0.001)
        assertEquals(1.0, LevelMeter.shareOf(0.0), 0.001)
        assertTrue(LevelMeter.shareOf(-25.0) in 0.4..0.9)
    }

    @Test
    fun `short buffers make about ten levels a second`() {
        val meter = LevelMeter()
        val levels = List(100) { meter.add(-20.0, 0.02) }.filterNotNull()

        assertTrue("${levels.size}", levels.size / 2 in 9..13)
        levels.forEach { assertEquals(-20.0, it.decibels, 0.001) }
    }

    @Test
    fun `a sound for half the time has half the power`() {
        val meter = LevelMeter()
        meter.add(Double.NEGATIVE_INFINITY, 0.05)

        assertEquals(-23.01, meter.add(-20.0, 0.05)!!.decibels, 0.01)
    }

    @Test
    fun `samples of 16 bit are measured against full scale`() {
        val pcm = ByteArray(3200)
        for (index in 0 until 1600) {
            val sample = (32767 * sin(index / 5.0)).toInt()
            pcm[2 * index] = sample.toByte()
            pcm[2 * index + 1] = (sample shr 8).toByte()
        }

        // A sine at full scale.
        assertEquals(-3.01, decibelsOf(pcm, pcm.size), 0.05)
        assertEquals(Double.NEGATIVE_INFINITY, decibelsOf(ByteArray(3200), 3200), 0.0)
    }
}
