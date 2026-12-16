package com.lotterfriends.antatime

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters
import kotlin.random.Random

/**
 * Zugriff auf die Daten der App aus dem nativen Teil (Benachrichtigungs-Aktionen).
 *
 * Die Flutter-Seite speichert über `shared_preferences` mit dem
 * SharedPreferences-Backend in derselben Datei (siehe lib/repository.dart),
 * Werte sind JSON-Strings.
 */
class TrackingStore(context: Context) {
    companion object {
        const val PREFS_FILE = "antatime"
        private const val KEY_SESSIONS = "sessions"
        private const val KEY_SETTINGS = "settings"
        private const val KEY_PROJECTS = "projects"
        const val KEY_STOPPED_DAY = "notificationStoppedDay"
        private const val KEY_ANIMATED_ICON = "animatedStatusIcon"

        /**
         * Wann eine Arbeitszeit hier (nativ) geändert wurde: `{id: ms}`. Der
         * Sync übernimmt diese Zeitpunkte, statt die Änderung erst beim
         * nächsten Öffnen der App zu datieren (sonst könnte sie eine
         * inzwischen auf einem anderen Gerät gemachte Änderung überschreiben).
         */
        const val KEY_NATIVE_CHANGES = "nativeChanges"

        /** Kürzere Unterbrechungen gelten nicht als Pause (wie `minBreak` in Dart). */
        private const val MIN_BREAK_MS = 60_000L

        private val statusClock: DateTimeFormatter = DateTimeFormatter.ofPattern("H:mm")
        private val statusDate: DateTimeFormatter = DateTimeFormatter.ofPattern("d.M.")

        private val isoLocal: DateTimeFormatter =
            DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS")

        /** Lesen-Ändern-Schreiben der Arbeitszeiten (native Aktionen und Dart). */
        private val LOCK = Any()
    }

    /**
     * Ersetzt die Arbeitszeiten durch [value], aber nur, wenn sie noch dem von
     * Dart geladenen Stand [expected] entsprechen (`null` = nicht vorhanden).
     * Sonst hat eine Benachrichtigungs-Aktion sie inzwischen geändert, und
     * Dart führt beides zusammen, statt diese Änderung zu überschreiben.
     */
    /** Liefert die gemerkten nativen Änderungen (ID → ms) und vergisst sie. */
    fun takeNativeChanges(): Map<String, Long> {
        synchronized(LOCK) {
            val raw = prefs.getString(KEY_NATIVE_CHANGES, null) ?: return emptyMap()
            prefs.edit().remove(KEY_NATIVE_CHANGES).commit()
            return try {
                val o = JSONObject(raw)
                o.keys().asSequence().associateWith { o.optLong(it) }
            } catch (e: Exception) {
                emptyMap()
            }
        }
    }

    fun compareAndSetSessions(expected: String?, value: String): Boolean {
        synchronized(LOCK) {
            if (prefs.getString(KEY_SESSIONS, null) != expected) return false
            return prefs.edit().putString(KEY_SESSIONS, value).commit()
        }
    }

    data class Session(val start: Instant, val end: Instant?)

    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS_FILE, Context.MODE_PRIVATE)

    private val zone: ZoneId get() = ZoneId.systemDefault()

    private fun sessionsJson(): JSONArray =
        try {
            JSONArray(prefs.getString(KEY_SESSIONS, null) ?: "[]")
        } catch (e: Exception) {
            JSONArray()
        }

    /** Dart schreibt lokale Zeiten ohne Zone (`DateTime.toIso8601String`). */
    private fun parse(value: String): Instant =
        try {
            LocalDateTime.parse(value).atZone(zone).toInstant()
        } catch (e: Exception) {
            OffsetDateTime.parse(value).toInstant()
        }

    private fun format(instant: Instant): String =
        LocalDateTime.ofInstant(instant, zone).format(isoLocal)

    /**
     * Zeitpunkt aus `<name>Utc` (exakt, siehe WorkSession.toJson in Dart) oder
     * sonst aus der Ortszeit `<name>`; `null`, wenn keins von beiden da ist.
     */
    private fun time(o: JSONObject, name: String): Instant? {
        val utc = o.optString("${name}Utc").takeIf { it.isNotEmpty() && !o.isNull("${name}Utc") }
        if (utc != null) {
            try { return Instant.parse(utc) } catch (e: Exception) { /* Ortszeit versuchen */ }
        }
        val local = if (o.has(name) && !o.isNull(name)) o.getString(name) else return null
        return parse(local)
    }

    private fun isRunning(o: JSONObject) = !o.has("end") || o.isNull("end")

    private fun setEnd(o: JSONObject, end: Instant?) {
        if (end == null) {
            o.remove("end")
            o.remove("endUtc")
        } else {
            o.put("end", format(end))
            o.put("endUtc", end.toString())
        }
    }

    /** Merkt sich, wann [id] hier geändert wurde (siehe [KEY_NATIVE_CHANGES]). */
    private fun changed(edit: SharedPreferences.Editor, id: String, now: Instant) {
        val map = try {
            JSONObject(prefs.getString(KEY_NATIVE_CHANGES, null) ?: "{}")
        } catch (e: Exception) {
            JSONObject()
        }
        map.put(id, now.toEpochMilli())
        edit.putString(KEY_NATIVE_CHANGES, map.toString())
    }

    fun sessions(): List<Session> {
        val arr = sessionsJson()
        val result = ArrayList<Session>(arr.length())
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            try {
                val start = time(o, "start") ?: continue
                result.add(Session(start, if (isRunning(o)) null else time(o, "end")))
            } catch (e: Exception) {
                // Ungültigen Eintrag überspringen
            }
        }
        return result
    }

    /** Einstellungen der App (JSON wie `Settings.toJson` in Dart). */
    fun settings(): JSONObject =
        try {
            JSONObject(prefs.getString(KEY_SETTINGS, null) ?: "{}")
        } catch (e: Exception) {
            JSONObject()
        }

    fun showNotification(): Boolean = settings().optBoolean("showNotification", true)

    /**
     * Drehendes Symbol in der Statusleiste gewünscht (Einstellung „Animiertes
     * Symbol“, Standard: aus – die Animation lässt die Systemoberfläche
     * dauerhaft neu zeichnen).
     */
    fun animatedIcon(): Boolean = prefs.getString(KEY_ANIMATED_ICON, null) == "on"

    /** „Feierabend“ wurde heute gedrückt → Benachrichtigung bis zum nächsten Start ausblenden. */
    fun stoppedToday(): Boolean =
        prefs.getString(KEY_STOPPED_DAY, null) == LocalDate.now(zone).toString()

    /**
     * Start/Pause umschalten (wie `Repository.toggle` in Dart).
     * Gibt `true` zurück, wenn danach eine Arbeitszeit läuft.
     */
    fun toggle(now: Instant = Instant.now()): Boolean {
        synchronized(LOCK) { return toggleLocked(now) }
    }

    private fun toggleLocked(now: Instant): Boolean {
        val arr = sessionsJson()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            if (isRunning(o)) {
                setEnd(o, now)
                val edit = prefs.edit().putString(KEY_SESSIONS, arr.toString())
                changed(edit, o.optString("id"), now)
                edit.commit()
                return false
            }
        }
        // Pausen unter einer Minute ignorieren (wie in Dart): den zuletzt
        // beendeten Abschnitt fortsetzen statt einen neuen zu beginnen.
        var last: JSONObject? = null
        var lastEnd: Instant? = null
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            if (isRunning(o)) continue
            val end = try { time(o, "end") } catch (e: Exception) { null } ?: continue
            if (lastEnd == null || end.isAfter(lastEnd)) { last = o; lastEnd = end }
        }
        if (last != null && lastEnd != null) {
            val gap = now.toEpochMilli() - lastEnd.toEpochMilli()
            if (gap in 0 until MIN_BREAK_MS) {
                setEnd(last, null)
                val edit = prefs.edit()
                    .putString(KEY_SESSIONS, arr.toString())
                    .remove(KEY_STOPPED_DAY)
                changed(edit, last.optString("id"), now)
                edit.commit()
                return true
            }
        }
        val id = (now.toEpochMilli() * 1000).toString(36) +
            Random.nextLong(0, 1L shl 32).toString(36)
        val session = JSONObject().put("id", id)
            .put("start", format(now))
            .put("startUtc", now.toString())
        autoProjectId(arr, now)?.let { session.put("projectId", it) }
        arr.put(session)
        val edit = prefs.edit()
            .putString(KEY_SESSIONS, arr.toString())
            .remove(KEY_STOPPED_DAY)
        changed(edit, id, now)
        edit.commit()
        return true
    }

    /**
     * Projekt für einen neuen Abschnitt (wie `AppData.autoProjectId` in Dart),
     * falls auf Projekte gebucht wird:
     *
     *  * nach einer Pause das der zuletzt beendeten Arbeitszeit von heute –
     *    außer das Weiterarbeiten im letzten Projekt ist ausgeschaltet oder
     *    heute wurde schon „Feierabend“ gewählt,
     *  * sonst das Standardprojekt des Wochentags (`weekdayProjects`).
     *
     * `null` = Standardprojekt – auch wenn es das Projekt nicht mehr gibt
     * oder es archiviert ist (`archivedProjects`).
     */
    private fun autoProjectId(arr: JSONArray, now: Instant): String? {
        val s = settings()
        if (!s.optBoolean("projectBooking", false)) return null
        val today = now.atZone(zone).toLocalDate()
        if (s.optBoolean("resumeLastProject", true) && !stoppedToday()) {
            var last: JSONObject? = null
            var lastEnd: Instant? = null
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                if (isRunning(o)) continue
                val end = try { time(o, "end") } catch (e: Exception) { null } ?: continue
                if (end.atZone(zone).toLocalDate() != today) continue
                if (lastEnd == null || end.isAfter(lastEnd)) { last = o; lastEnd = end }
            }
            val booked = last
            if (booked != null) return existingProject(booked, "projectId")
        }
        val weekdays = s.optJSONObject("weekdayProjects") ?: return null
        // 1 = Montag … 7 = Sonntag, wie `DateTime.weekday` in Dart.
        return existingProject(weekdays, today.dayOfWeek.value.toString())
    }

    /**
     * Projekt-ID im Feld [key] von [o], falls es das Projekt (noch) gibt und
     * es nicht archiviert ist.
     */
    private fun existingProject(o: JSONObject, key: String): String? {
        if (!o.has(key) || o.isNull(key)) return null
        val id = o.optString(key).takeIf { it.isNotEmpty() } ?: return null
        val archived = settings().optJSONArray("archivedProjects")
        if (archived != null) {
            for (i in 0 until archived.length()) {
                if (archived.optString(i) == id) return null
            }
        }
        val projects = try {
            JSONArray(prefs.getString(KEY_PROJECTS, null) ?: "[]")
        } catch (e: Exception) {
            JSONArray()
        }
        for (i in 0 until projects.length()) {
            if (projects.optJSONObject(i)?.optString("id") == id) return id
        }
        return null
    }

    /** Laufende Arbeitszeit beenden und die Benachrichtigung für heute ausblenden. */
    fun stop(now: Instant = Instant.now()) {
        if (sessions().any { it.end == null }) toggle(now)
        prefs.edit().putString(KEY_STOPPED_DAY, LocalDate.now(zone).toString()).commit()
    }

    /**
     * Heute gearbeitete Zeit in ms (Arbeitszeiten über Mitternacht anteilig),
     * nach Abzug fehlender Pause wie `BalanceCalculator.statsFor` in Dart.
     */
    fun workedTodayMs(now: Instant = Instant.now()): Long {
        val today = LocalDate.now(zone)
        return workedMs(today, today.plusDays(1), now)
    }

    /** Montag der laufenden Woche. */
    fun weekStart(): LocalDate =
        LocalDate.now(zone).with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))

    /** In dieser Woche (Montag bis Sonntag) gearbeitete Zeit in ms. */
    fun workedWeekMs(now: Instant = Instant.now()): Long {
        val monday = weekStart()
        return workedMs(monday, monday.plusDays(7), now)
    }

    /** Gearbeitete Zeit von [from] bis vor [until] in ms, je Tag nach Pausenabzug. */
    private fun workedMs(from: LocalDate, until: LocalDate, now: Instant): Long {
        val sessions = sessions().sortedBy { it.start }
        val settings = settings()
        var total = 0L
        var day = from
        while (day.isBefore(until)) {
            total += dayWork(day, sessions, settings, now).netMs
            day = day.plusDays(1)
        }
        return total
    }

    /** Arbeitszeit eines Tages: erfasst, Pausen nach § 4 ArbZG und ob abgezogen wird. */
    private class DayWork(val grossMs: Long, val breaksMs: Long, val deducts: Boolean) {
        val netMs: Long get() = if (deducts) grossMs - LabourLaw.deductionMs(grossMs, breaksMs) else grossMs
    }

    private fun dayWork(day: LocalDate, sorted: List<Session>, settings: JSONObject, now: Instant): DayWork {
        val dayStart = day.atStartOfDay(zone).toInstant()
        val dayEnd = day.plusDays(1).atStartOfDay(zone).toInstant()
        val onDay = sorted.filter { s ->
            val end = s.end ?: now
            s.start.isBefore(dayEnd) && end.isAfter(dayStart)
        }
        var gross = 0L
        var breaks = 0L
        for ((i, s) in onDay.withIndex()) {
            val start = maxOf(s.start, dayStart)
            val end = minOf(s.end ?: now, dayEnd)
            if (end.isAfter(start)) gross += end.toEpochMilli() - start.toEpochMilli()
            val prevEnd = if (i > 0) onDay[i - 1].end else null
            if (prevEnd != null) {
                val gap = s.start.toEpochMilli() - prevEnd.toEpochMilli()
                if (gap >= LabourLaw.MIN_BREAK_MS) breaks += gap
            }
        }
        if (day == now.atZone(zone).toLocalDate()) breaks += plannedAutoBreakMs(day, onDay, settings, now)
        return DayWork(gross, breaks, deductsOn(day, settings))
    }

    /**
     * Heute noch anstehende automatische Pause – sie zählt schon als
     * genommen, damit nichts doppelt abgezogen wird (wie
     * `_plannedAutoBreak` in lib/balance.dart).
     */
    private fun plannedAutoBreakMs(day: LocalDate, onDay: List<Session>, settings: JSONObject, now: Instant): Long {
        if (!settings.optBoolean("autoBreak", false)) return 0
        val length = settings.optInt("autoBreakLength", 30)
        if (length < 1) return 0
        val minutes = settings.optInt("autoBreakMinutes", 12 * 60)
        val from = day.atTime(minutes / 60, minutes % 60).atZone(zone).toInstant()
        val until = from.plusSeconds(length * 60L)
        if (!now.isBefore(until)) return 0
        val last = onDay.lastOrNull() ?: return 0
        val end = last.end
        val pending = if (end == null) now.isBefore(from) && last.start.isBefore(from) else end == from
        return if (pending) length * 60_000L else 0
    }

    /**
     * Wird am [day] fehlende Pause abgezogen? Für Tage früherer Zeiträume
     * (`periods`) gelten deren Werte – fehlen sie dort, war der Abzug aus
     * (wie `Settings.forPeriod` in Dart).
     */
    private fun deductsOn(day: LocalDate, settings: JSONObject): Boolean {
        val periods = settings.optJSONArray("periods")
        var values: JSONObject = settings
        var until: LocalDate? = null
        if (periods != null) {
            for (i in 0 until periods.length()) {
                val p = periods.optJSONObject(i) ?: continue
                val u = try {
                    LocalDate.parse(p.optString("until"))
                } catch (e: Exception) {
                    continue
                }
                if (!day.isAfter(u) && (until == null || u.isBefore(until))) {
                    until = u
                    values = p.optJSONObject("values") ?: JSONObject()
                }
            }
        }
        return values.optBoolean("labourLaw", false) && values.optBoolean("labourLawDeductBreaks", false)
    }

    /**
     * Wie lange die laufende Arbeitszeit noch laufen muss, bis heute [netMs]
     * gearbeitet sind (≤ 0: schon erreicht) – mit Pausenabzug wächst die
     * Arbeitszeit nicht gleichmäßig.
     */
    fun msUntilTodayReaches(netMs: Long, now: Instant = Instant.now()): Long {
        val today = now.atZone(zone).toLocalDate()
        val w = dayWork(today, sessions().sortedBy { it.start }, settings(), now)
        return if (w.deducts) LabourLaw.grossForNetMs(netMs, w.breaksMs) - w.grossMs else netMs - w.netMs
    }

    /** Wie [msUntilTodayReaches], für [targetMs] in der laufenden Woche. */
    fun msUntilWeekReaches(targetMs: Long, now: Instant = Instant.now()): Long {
        val remaining = targetMs - workedWeekMs(now)
        if (remaining <= 0) return remaining
        return msUntilTodayReaches(workedTodayMs(now) + remaining, now)
    }

    /**
     * Läuft die Arbeitszeit, während gerade fehlende Pause abgezogen wird,
     * bleibt die Arbeitszeit von heute stehen: so viele ms noch (0 = sie
     * wächst normal).
     */
    fun todayStandstillMs(now: Instant = Instant.now()): Long {
        if (running() == null) return 0
        val today = now.atZone(zone).toLocalDate()
        val w = dayWork(today, sessions().sortedBy { it.start }, settings(), now)
        if (!w.deducts) return 0
        val end = LabourLaw.grossForNetMs(w.netMs + 1, w.breaksMs) - 1
        return maxOf(0, end - w.grossMs)
    }

    /** Ende der letzten Arbeitszeit von heute (für die Pausen-Anzeige). */
    fun lastEndToday(): Instant? {
        val dayStart = LocalDate.now(zone).atStartOfDay(zone).toInstant()
        return sessions().mapNotNull { it.end }.filter { !it.isBefore(dayStart) }.maxOrNull()
    }

    fun running(): Session? = sessions().firstOrNull { it.end == null }

    /**
     * Kurzer Stand für Widget und Kachel: „Läuft seit 8:12“, „Pause seit
     * 12:00“ oder „Bereit“. Begann die laufende Arbeitszeit vor heute, steht
     * der Tag davor („gestern 8:12“, „13.12. 8:12“).
     */
    fun statusText(now: Instant = Instant.now()): String {
        val running = running()
        if (running != null) return "Läuft seit ${sinceText(running.start, now)}"
        val end = lastEndToday() ?: return "Bereit"
        return "Pause seit ${sinceText(end, now)}"
    }

    private fun sinceText(at: Instant, now: Instant): String {
        val time = at.atZone(zone)
        val clock = statusClock.format(time)
        val days = ChronoUnit.DAYS.between(time.toLocalDate(), now.atZone(zone).toLocalDate())
        return when {
            days <= 0L -> clock
            days == 1L -> "gestern $clock"
            else -> "${statusDate.format(time)} $clock"
        }
    }

    /** Wurde heute schon gestartet (oder läuft eine Arbeitszeit)? Wie `startedOn` in Dart. */
    fun startedToday(): Boolean {
        val today = LocalDate.now(zone)
        return sessions().any { it.end == null || it.start.atZone(zone).toLocalDate() == today }
    }

    /** Arbeitszeit starten, falls keine läuft. */
    fun start(now: Instant = Instant.now()) {
        if (running() == null) toggle(now)
    }
}
