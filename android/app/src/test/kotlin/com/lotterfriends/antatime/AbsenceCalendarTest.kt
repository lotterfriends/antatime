package com.lotterfriends.antatime

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant

class AbsenceCalendarTest {
    private fun event(id: String, title: String = "Urlaub") =
        AbsenceCalendar.Event(id, title, start = 0, end = 1, note = null, busy = true)

    @Test
    fun `ganztaegig ab Mitternacht UTC`() {
        val event = AbsenceCalendar.parse(
            mapOf(
                "id" to "a", "title" to "Urlaub", "start" to "2026-12-28",
                "end" to "2027-01-01", "note" to null, "busy" to false,
            ),
        )!!
        assertEquals(Instant.parse("2026-12-28T00:00:00Z").toEpochMilli(), event.start)
        assertEquals(Instant.parse("2027-01-01T00:00:00Z").toEpochMilli(), event.end)
        assertEquals(false, event.busy)
        assertNull(AbsenceCalendar.parse(mapOf("title" to "ohne Kennung")))
    }

    @Test
    fun `nur Unterschiede werden geschrieben`() {
        val changes = AbsenceCalendar.changes(
            existing = listOf(
                1L to event("bleibt"),
                2L to event("neuer Titel", "Urlaub"),
                3L to event("geloescht"),
                4L to event("bleibt"), // doppelt
                5L to null, // ohne Kennung
            ),
            wanted = listOf(event("bleibt"), event("neuer Titel", "Krank"), event("neu")),
        )
        assertEquals(listOf(3L, 4L, 5L), changes.delete)
        assertEquals(mapOf(2L to event("neuer Titel", "Krank")), changes.update)
        assertEquals(listOf(event("neu")), changes.insert)
    }
}
