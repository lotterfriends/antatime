package com.lotterfriends.antatime

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant

class ForgottenReminderTest {
    private fun at(time: String) = Instant.parse("2026-11-09T$time:00Z")

    private fun session(start: String, end: String? = null) =
        TrackingStore.Session(at(start), end?.let(::at))

    @Test
    fun `Block reicht ueber Pausen zurueck`() {
        val block = ForgottenReminder.block(
            listOf(session("08:00", "12:00"), session("12:30", "14:00"), session("14:00")),
        )!!
        assertEquals(at("08:00"), block.since)
        assertEquals(at("14:00"), block.runningSince)
        assertEquals(330 * 60_000L, block.workedBeforeMs)
    }

    @Test
    fun `langer Abstand beginnt neu`() {
        val block = ForgottenReminder.block(listOf(session("06:00", "14:00"), session("18:00")))!!
        assertEquals(at("18:00"), block.since)
        assertEquals(0L, block.workedBeforeMs)
    }

    @Test
    fun `fragt nach der Schwelle, aber nicht gleich nach dem Start`() {
        val tenHours = 600 * 60_000L
        val day = ForgottenReminder.block(listOf(session("08:00")))!!
        assertEquals(at("18:00").toEpochMilli(), ForgottenReminder.askAt(day, tenHours, 0L))
        assertEquals(
            at("20:15").toEpochMilli(),
            ForgottenReminder.askAt(day, tenHours, at("20:15").toEpochMilli()),
        )
        val evening = ForgottenReminder.block(listOf(session("08:00", "18:30"), session("20:00")))!!
        assertEquals(at("21:00").toEpochMilli(), ForgottenReminder.askAt(evening, tenHours, 0L))
    }

    @Test
    fun `ohne laufende Arbeitszeit kein Block`() {
        assertNull(ForgottenReminder.block(listOf(session("08:00", "12:00"))))
    }
}
