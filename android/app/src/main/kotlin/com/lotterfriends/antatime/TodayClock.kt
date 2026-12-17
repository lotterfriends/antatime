package com.lotterfriends.antatime

import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews

/**
 * Anzeige „Heute“ in Widget und Benachrichtigung: läuft die Zeit, ein
 * Chronometer, steht sie (Pause, nichts erfasst, Stillstand durch
 * Pausenabzug), fester Text.
 *
 * Ein angehaltener Chronometer reicht dafür nicht: Er zeigt beim Zeichnen
 * `elapsedRealtime() − Basis`. Baut der Launcher das Widget später neu auf
 * (Neustart des Launchers, Wechsel der Seite, Drehen), wird die Basis neu
 * gesetzt und der Chronometer rechnet mit der neuen Uhrzeit – die Anzeige
 * wächst dann um die seit dem letzten Neuzeichnen vergangene Zeit, obwohl
 * nichts läuft; nach einem Neustart des Geräts (Basis aus der alten
 * Laufzeit) kommen beliebige Werte heraus.
 */
object TodayClock {
    /**
     * Zeigt [workedMs] in [chronoId] (läuft weiter) oder [textId] (steht).
     * [format] wie bei [RemoteViews.setChronometer], `%s` für die Zeit.
     */
    fun apply(
        views: RemoteViews,
        chronoId: Int,
        textId: Int,
        workedMs: Long,
        ticking: Boolean,
        format: String? = null,
    ) {
        if (ticking) {
            views.setChronometer(chronoId, SystemClock.elapsedRealtime() - workedMs, format, true)
            views.setViewVisibility(chronoId, View.VISIBLE)
            views.setViewVisibility(textId, View.GONE)
        } else {
            // Angehalten lassen, damit er unsichtbar nicht weiterzählt.
            views.setChronometer(chronoId, SystemClock.elapsedRealtime(), format, false)
            views.setTextViewText(textId, text(workedMs, format))
            views.setViewVisibility(chronoId, View.GONE)
            views.setViewVisibility(textId, View.VISIBLE)
        }
    }

    /** Läuft die Anzeige weiter? Nur bei laufender Arbeitszeit ohne Stillstand. */
    fun ticks(running: Boolean, standstillMs: Long): Boolean = running && standstillMs == 0L

    /** Fester Text im Format des Chronometers. */
    fun text(workedMs: Long, format: String? = null): String {
        val time = elapsed(workedMs)
        return format?.replace("%s", time) ?: time
    }

    /**
     * Wie der Chronometer (DateUtils.formatElapsedTime): „H:MM:SS“ ab einer
     * Stunde, sonst „MM:SS“; angefangene Sekunden zählen nicht.
     */
    fun elapsed(ms: Long): String {
        val total = maxOf(0L, ms) / 1000
        val h = total / 3600
        val m = total / 60 % 60
        val s = total % 60
        return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%02d:%02d".format(m, s)
    }
}
