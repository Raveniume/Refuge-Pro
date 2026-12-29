package com.refuge.next.data

import org.junit.Assert.*
import org.junit.Test

class LoadoutHistoryTest {
    private val key = LoadoutHistory.Key("member", "LIVE", "5.0.0-live.13486822", "test_ship", 1)

    @Test
    fun repeatedAdjustmentsCanBeReversedAndBranched() {
        val history = LoadoutHistory(depth = 2)
        assertFalse(history.view(key, "base").undo)
        history.record(key, "base", "a", "equip")
        history.record(key, "a", "b", "consumer")
        history.record(key, "b", "c", "adjust")
        assertEquals("b", history.target(key, "c", false))
        history.record(key, "c", "b", "undo")
        assertEquals("c", history.target(key, "b", true))
        history.record(key, "b", "c", "redo")
        history.record(key, "c", "b", "undo")
        history.record(key, "b", "a", "undo")
        assertNull(history.target(key, "a", false))
        assertTrue(history.view(key, "a").redo)
        history.record(key, "a", "a", "save")
        assertTrue(history.view(key, "a").redo)
        history.record(key, "a", "new", "equip")
        assertNull(history.target(key, "new", true))
        assertEquals("a", history.target(key, "new", false))
    }

    @Test
    fun undoNeverReusesAnotherBuildOrAnOutdatedWorkingCopy() {
        val history = LoadoutHistory()
        history.record(key, "old", "new", "reset")
        listOf(
                key.copy(owner = "second"),
                key.copy(branch = "PTU"),
                key.copy(version = "5.0.1"),
                key.copy(slot = 2),
                key.copy(ship = "variant"),
            )
            .forEach { assertNull(history.target(it, "new", false)) }
        assertEquals("old", history.target(key, "new", false))
        assertFalse(history.view(key, "external edit").undo)
        assertNull(history.target(key, "new", false))
    }
}
