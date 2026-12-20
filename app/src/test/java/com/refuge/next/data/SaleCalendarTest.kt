package com.refuge.next.data

import java.time.Instant
import org.junit.Assert.*
import org.junit.Test

class SaleCalendarTest {
    private val now = Instant.parse("2026-12-30T21:00:01Z")
    private val start = Instant.parse("2026-12-31T23:00:00Z").toEpochMilli()

    @Test fun wavesFollowAbsoluteUtcAndFoldUnicode() {
        val text = saleCalendar("舰船".repeat(18) + ",A;B", start, 3, 8, now)
        assertEquals(3, text.lines().count { it == "BEGIN:VEVENT" })
        assertEquals(3, text.lines().filter { it.startsWith("UID:") }.distinct().size)
        assertEquals(3, text.lines().count { it == "TRIGGER:-PT5M" })
        assertTrue(text.lines().all { it.toByteArray().size <= 75 })
        assertTrue(text.replace("\r\n ", "").contains("\\,A\\;B  (2/3)"))
        assertTrue(text.contains("DTSTART:20270101T070000Z"))
        assertTrue(text.contains("DTEND:20270101T151500Z"))
    }
    @Test fun rejectsInvalidWindowsAndInjectedFields() {
        for (bad in listOf("\r\nBEGIN:VEVENT", " ", "X".repeat(61))) {
            assertThrows(IllegalArgumentException::class.java) { saleCalendar(bad, start, 3, 8, now) }
        }
        assertThrows(IllegalArgumentException::class.java) { saleCalendar("A", start, 9, 8, now) }
        assertThrows(IllegalArgumentException::class.java) { saleCalendar("A", start, 1, 6, now.plusSeconds(999999)) }
    }
}
