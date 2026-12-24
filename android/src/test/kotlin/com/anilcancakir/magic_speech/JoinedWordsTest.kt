package com.anilcancakir.magic_speech

import org.junit.Assert.assertEquals
import org.junit.Test

class JoinedWordsTest {
    private val words = JoinedWords()

    @Test
    fun `a partial replaces the one before it`() {
        words.hear("bir")
        words.hear("bir iki")

        assertEquals("bir iki", words.text)
    }

    @Test
    fun `the next recognition goes on behind the last one`() {
        words.hear("bir iki")
        words.keep()
        assertEquals("bir iki", words.text)

        words.hear("üç")
        assertEquals("bir iki üç", words.text)
    }

    @Test
    fun `a result without words takes nothing away`() {
        words.hear("bir")
        words.hear("")
        words.keep()
        words.keep()

        assertEquals("bir", words.text)
    }
}
