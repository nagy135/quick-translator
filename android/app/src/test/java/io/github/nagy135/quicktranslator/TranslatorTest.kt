package io.github.nagy135.quicktranslator

import org.junit.Assert.*
import org.junit.Test

class TranslatorTest {
    @Test fun connectionRules() {
        assertEquals(BuildConfig.DEBUG, Server("http://127.0.0.1:8787", "token").valid())
        assertTrue(Server("https://example.org", "token").valid())
        assertFalse(Server("http://example.org", "token").valid())
        assertFalse(Server("https://user:pass@example.org", "token").valid())
        assertFalse(Server("https://example.org", "bad\ntoken").valid())
        assertFalse(Server("https://example.org", "").valid())
    }

    @Test fun highlightsOnlyChangedWords() {
        val result = "Für mich  ist das\neine Frage."
        val display = highlight("Für mich ist das ein Frage.", result)
        assertEquals(result, display.text)
        assertEquals(listOf("eine"), display.spanStyles.map { result.substring(it.start, it.end) })
        assertTrue(highlight("a ".repeat(1000), "b").spanStyles.isEmpty())
    }
}
