package com.anilcancakir.magic_speech

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RefusalsTest {
    @Test
    fun `only the third refusal in a row is the last`() {
        val refusals = Refusals()

        assertTrue(refusals.allowNextAfter(5))
        assertTrue(refusals.allowNextAfter(5))
        assertTrue("a recognition that ran starts the count anew", refusals.allowNextAfter(5000))
        assertTrue(refusals.allowNextAfter(5))
        assertTrue(refusals.allowNextAfter(5))
        assertFalse(refusals.allowNextAfter(5))
    }

    @Test
    fun `a short recognition that brought words is no refusal`() {
        val refusals = Refusals()

        repeat(5) { assertTrue(refusals.allowNextAfter(5, broughtWords = true)) }
    }
}
