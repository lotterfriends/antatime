package com.lotterfriends.antatime

/** Pausen nach § 4 ArbZG – wie lib/labour_law.dart. */
object LabourLaw {
    /** Kürzere Unterbrechungen zählen nicht als Ruhepause. */
    const val MIN_BREAK_MS = 15 * 60_000L

    private const val H6 = 6 * 3_600_000L
    private const val H9 = 9 * 3_600_000L
    private const val M30 = 30 * 60_000L
    private const val M45 = 45 * 60_000L

    /** Pflichtpause bei [workedMs] Arbeitszeit: 30 min über 6 h, 45 min über 9 h. */
    fun requiredBreakMs(workedMs: Long): Long = when {
        workedMs > H9 -> M45
        workedMs > H6 -> M30
        else -> 0
    }

    /** Abzuziehende fehlende Pause – nur so viel wie nötig (wie `legalBreakDeduction`). */
    fun deductionMs(workedMs: Long, breaksMs: Long): Long =
        listOf(0L, M30 - breaksMs, M45 - breaksMs, workedMs - H6, workedMs - H9)
            .filter { it in 0..workedMs }
            .sorted()
            .firstOrNull { breaksMs + it >= requiredBreakMs(workedMs - it) }
            ?: 0

    /** Erfasste Zeit, ab der nach Abzug [netMs] erreicht ist (wie `grossForNet`). */
    fun grossForNetMs(netMs: Long, breaksMs: Long): Long {
        val missing = requiredBreakMs(netMs) - breaksMs
        return if (missing < 0) netMs else netMs + missing
    }
}
