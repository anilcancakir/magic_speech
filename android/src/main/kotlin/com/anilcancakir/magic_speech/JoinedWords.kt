package com.anilcancakir.magic_speech

/** The words of several phrases and recognitions as one text. */
internal class JoinedWords {
    /** The words of the phrases that ended. */
    private var kept = ""

    /** Everything heard so far. */
    var text = ""
        private set

    /** Takes the words of the running phrase, all of them each time. */
    fun hear(words: String) {
        // A recogniser may close with an empty result after good partial ones.
        if (words.isEmpty()) return

        text = if (kept.isEmpty()) words else "$kept $words"
    }

    /** The phrase ended, and the next one goes on behind it. */
    fun keep() {
        kept = text
    }
}
