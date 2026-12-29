package io.github.nagy135.quicktranslator

import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Assert.*
import org.junit.Test

class HistoryTest {
    @Test fun savesUnfinishedTextOnceAndRestoresWithoutCopyingOrResubmitting() {
        val history = TestHistory()
        val model = Translator { history.it() }
        model.edit("   ")
        model.saveDraft()
        assertTrue(history.rows.isEmpty())
        model.edit("unfinished", Mode.EN_DE, true)
        val saved = HistoryEntry("Ich habe ein Frage.", Mode.FIX, false, "Ich habe eine Frage.")
        model.restore(saved)
        assertEquals("unfinished", history.rows.single().text)
        assertTrue(history.rows.single().prettify)
        assertEquals(Mode.EN_DE, history.rows.single().mode)
        assertNull(history.rows.single().result)
        assertEquals(Mode.FIX, model.mode)
        assertFalse(model.prettify)
        assertEquals(saved.text, model.text)
        assertEquals(saved.result, model.result)
        assertFalse(model.pendingCopy)
        assertFalse(model.busy)
        model.saveDraft()
        model.restore(history.rows.single())
        model.saveDraft()
        assertEquals("unfinished", model.text)
        assertEquals("", model.result)
        assertEquals(1, history.rows.size)
    }

    @Test fun searchesBothSidesOfTranslationsAndDrafts() {
        val entry = HistoryEntry("Good morning", Mode.EN_DE, false, "Guten Morgen")
        assertTrue(entry.matches("GOOD"))
        assertTrue(entry.matches("morgen"))
        assertFalse(entry.matches("abend"))
        assertFalse(entry.copy(result = null).matches("morgen"))
    }
}

class TestHistory : HistoryDao {
    val rows = mutableListOf<HistoryEntry>()
    override fun insert(entry: HistoryEntry) { rows.add(entry) }
    override fun complete(id: String, answer: String) {
        val index = rows.indexOfFirst { it.id == id }
        if (index >= 0) rows[index] = rows[index].copy(result = answer)
    }
    override fun observe() = MutableStateFlow(rows.toList())
    override fun delete(entry: HistoryEntry) { rows.remove(entry) }
    override fun clear() { rows.clear() }
}
