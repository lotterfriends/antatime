package com.lotterfriends.antatime

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TodayClockTest {
    @Test
    fun `laeuft nur bei laufender Arbeitszeit ohne Stillstand`() {
        assertTrue(TodayClock.ticks(running = true, standstillMs = 0))
        assertFalse(TodayClock.ticks(running = true, standstillMs = 60_000))
        // Gestoppt oder nichts erfasst: fester Text, kein Chronometer,
        // sonst wächst die Anzeige beim Neuaufbau des Widgets.
        assertFalse(TodayClock.ticks(running = false, standstillMs = 0))
    }

    @Test
    fun `fester Text im Format des Chronometers`() {
        assertEquals("00:00", TodayClock.elapsed(0))
        assertEquals("00:59", TodayClock.elapsed(59_999))
        assertEquals("59:59", TodayClock.elapsed(3_599_000))
        assertEquals("1:00:00", TodayClock.elapsed(3_600_000))
        assertEquals("7:59:12", TodayClock.elapsed(((7 * 60 + 59) * 60 + 12) * 1000L + 400))
        assertEquals("12:05:03", TodayClock.elapsed(((12 * 60 + 5) * 60 + 3) * 1000L))
        assertEquals("00:00", TodayClock.elapsed(-5_000))
    }

    @Test
    fun `fester Text mit Format der Benachrichtigung`() {
        assertEquals("Heute: 1:30:00", TodayClock.text(5_400_000, "Heute: %s"))
        assertEquals("1:30:00", TodayClock.text(5_400_000))
    }
}
