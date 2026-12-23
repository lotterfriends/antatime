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

        /** Wie `projectColorCount` und `projectShadeCount` in Dart. */
        const val PROJECT_COLORS = 6
        const val PROJECT_SHADES = 3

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
    private fun changed(edit: SharedPreferences.Editor, id: String, now: Instant) =
        changed(edit, listOf(id), now)

    private fun changed(edit: SharedPreferences.Editor, ids: List<String>, now: Instant) {
        val map = try {
            JSONObject(prefs.getString(KEY_NATIVE_CHANGES, null) ?: "{}")
        } catch (e: Exception) {
            JSONObject()
        }
        for (id in ids) map.put(id, now.toEpochMilli())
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
        val id = addSession(arr, now, autoProjectId(arr, now))
        val edit = prefs.edit()
            .putString(KEY_SESSIONS, arr.toString())
            .remove(KEY_STOPPED_DAY)
        changed(edit, id, now)
        edit.commit()
        return true
    }

    /** Hängt einen ab [now] laufenden Abschnitt an [arr] an; gibt seine ID zurück. */
    private fun addSession(arr: JSONArray, now: Instant, projectId: String?): String {
        val id = (now.toEpochMilli() * 1000).toString(36) +
            Random.nextLong(0, 1L shl 32).toString(36)
        val session = JSONObject().put("id", id)
            .put("start", format(now))
            .put("startUtc", now.toString())
        projectId?.let { session.put("projectId", it) }
        arr.put(session)
        return id
    }

    /**
     * Startet im Projekt [projectId] (`null` = Standardprojekt) bzw. bucht
     * die laufende Arbeitszeit ab jetzt darauf – für das Projekt-Widget
     * ([ProjectsWidget]), wie `AppState.toggle` mit `chooseProject` und
     * `AppState.switchProject` in Dart:
     *
     *  * Läuft nichts: neuer Abschnitt im Projekt; nach weniger als einer
     *    Minute Pause wird der letzte fortgesetzt, falls er im selben lief.
     *  * Läuft ein anderes Projekt: Der Abschnitt endet, und ohne Pause
     *    beginnt ein neuer im gewählten. Läuft er erst seit weniger als
     *    einer Minute, wird er stattdessen umgebucht.
     *  * Läuft das Projekt schon: nichts.
     *
     * Ein gelöschtes oder archiviertes Projekt zählt als Standardprojekt.
     * Gibt zurück, ob sich etwas geändert hat.
     */
    fun startProject(projectId: String?, now: Instant = Instant.now()): Boolean {
        synchronized(LOCK) {
            val target = projectId?.takeIf { activeProject(it) }
            val arr = sessionsJson()
            var running: JSONObject? = null
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                if (isRunning(o)) { running = o; break }
            }
            val edit = prefs.edit()
            if (running != null) {
                if (bookedProject(running) == target) return false
                val ids = ArrayList<String>()
                val start = try { time(running, "start") } catch (e: Exception) { null }
                if (start != null && now.toEpochMilli() - start.toEpochMilli() < MIN_BREAK_MS) {
                    if (target == null) running.remove("projectId") else running.put("projectId", target)
                } else {
                    setEnd(running, now)
                    ids.add(addSession(arr, now, target))
                }
                ids.add(running.optString("id"))
                changed(edit, ids, now)
                edit.putString(KEY_SESSIONS, arr.toString()).commit()
                return true
            }
            var last: JSONObject? = null
            var lastEnd: Instant? = null
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val end = try { time(o, "end") } catch (e: Exception) { null } ?: continue
                if (lastEnd == null || end.isAfter(lastEnd)) { last = o; lastEnd = end }
            }
            val gap = if (lastEnd != null) now.toEpochMilli() - lastEnd.toEpochMilli() else -1
            val lastProject = last?.takeIf { it.has("projectId") && !it.isNull("projectId") }
                ?.optString("projectId")?.takeIf { it.isNotEmpty() }
            if (last != null && gap in 0 until MIN_BREAK_MS && lastProject == target) {
                setEnd(last, null)
                changed(edit, last.optString("id"), now)
            } else {
                changed(edit, addSession(arr, now, target), now)
            }
            edit.putString(KEY_SESSIONS, arr.toString()).remove(KEY_STOPPED_DAY).commit()
            return true
        }
    }

    private fun projectsJson(): JSONArray =
        try {
            JSONArray(prefs.getString(KEY_PROJECTS, null) ?: "[]")
        } catch (e: Exception) {
            JSONArray()
        }

    private fun stringSet(arr: JSONArray?): Set<String> {
        val set = HashSet<String>()
        if (arr != null) for (i in 0 until arr.length()) arr.optString(i).takeIf { it.isNotEmpty() }?.let(set::add)
        return set
    }

    /** Gibt es das Projekt [id], und ist es nicht archiviert? */
    private fun activeProject(id: String): Boolean {
        if (id in stringSet(settings().optJSONArray("archivedProjects"))) return false
        val projects = projectsJson()
        for (i in 0 until projects.length()) {
            if (projects.optJSONObject(i)?.optString("id") == id) return true
        }
        return false
    }

    /**
     * Projekt, auf das der Abschnitt [o] gebucht ist; `null` =
     * Standardprojekt, auch für ein gelöschtes (wie `AppData.projectById`).
     */
    private fun bookedProject(o: JSONObject): String? {
        if (!o.has("projectId") || o.isNull("projectId")) return null
        val id = o.optString("projectId")
        val projects = projectsJson()
        for (i in 0 until projects.length()) {
            if (projects.optJSONObject(i)?.optString("id") == id) return id
        }
        return null
    }

    /** Projekt der laufenden Arbeitszeit; `null` = Standardprojekt oder keine läuft. */
    fun runningProjectId(): String? {
        val arr = sessionsJson()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            if (isRunning(o)) return bookedProject(o)
        }
        return null
    }

    /** Name des Projekts [id]; `null`, wenn es das nicht (mehr) gibt. */
    fun projectName(id: String): String? {
        val projects = projectsJson()
        for (i in 0 until projects.length()) {
            val p = projects.optJSONObject(i) ?: continue
            if (p.optString("id") == id) return p.optString("name")
        }
        return null
    }

    /** Alle auf das Projekt [id] gebuchte Zeit in ms, wie erfasst (ohne Pausenabzug). */
    fun projectGrossMs(id: String, now: Instant = Instant.now()): Long {
        val arr = sessionsJson()
        var total = 0L
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            if (o.isNull("projectId") || o.optString("projectId") != id) continue
            try {
                val start = time(o, "start") ?: continue
                val end = (if (isRunning(o)) now else time(o, "end")) ?: continue
                if (end.isAfter(start)) total += end.toEpochMilli() - start.toEpochMilli()
            } catch (e: Exception) {
                // Ungültigen Eintrag überspringen
            }
        }
        return total
    }

    /** Wird auf Projekte gebucht (Einstellung „Auf Projekte buchen“)? */
    fun projectBooking(): Boolean = settings().optBoolean("projectBooking", false)

    /**
     * Eine Zeile des Projekt-Widgets: ein Projekt ([header] = false, [id]
     * `null` = Standardprojekt) oder die Überschrift einer Gruppe. [color]
     * und [shade] sind Plätze der Palette (siehe project_color.dart);
     * [color] `null` = Farben ausgeschaltet; [accent] = Grundfarbe der App.
     */
    data class ProjectRow(
        val id: String?,
        val name: String,
        val header: Boolean = false,
        val color: Int? = null,
        val shade: Int = 0,
        val accent: Boolean = false,
        val running: Boolean = false,
    )

    /**
     * Die Projekte, die zur Wahl stehen, wie in der Auswahl der App
     * (`AppData.projectSections`): das Standardprojekt, die nicht
     * archivierten ohne Gruppe, dann je Gruppe eine Überschrift und ihre
     * Projekte – in der Reihenfolge der App. Leer, wenn nicht auf Projekte
     * gebucht wird.
     */
    fun projectRows(): List<ProjectRow> {
        val s = settings()
        if (!s.optBoolean("projectBooking", false)) return emptyList()
        val projects = ArrayList<Pair<String, String>>()
        val arr = projectsJson()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val id = o.optString("id").takeIf { it.isNotEmpty() } ?: continue
            projects.add(id to o.optString("name"))
        }
        // Wie `sortProjects` in Dart: nach `projectOrder`, der Rest dahinter
        // nach Namen und ID.
        val rank = HashMap<String, Int>()
        s.optJSONArray("projectOrder")?.let { order ->
            for (i in 0 until order.length()) rank.putIfAbsent(order.optString(i), rank.size)
        }
        projects.sortWith { a, b ->
            val ra = rank[a.first]
            val rb = rank[b.first]
            when {
                ra != null && rb != null -> ra.compareTo(rb)
                ra != null -> -1
                rb != null -> 1
                else -> {
                    val c = a.second.lowercase().compareTo(b.second.lowercase())
                    if (c != 0) c else a.first.compareTo(b.first)
                }
            }
        }
        val archived = stringSet(s.optJSONArray("archivedProjects"))
        val known = projects.map { it.first }.toSet()

        var runningJson: JSONObject? = null
        val sessions = sessionsJson()
        for (i in 0 until sessions.length()) {
            val o = sessions.optJSONObject(i) ?: continue
            if (isRunning(o)) { runningJson = o; break }
        }
        val isRunning = runningJson != null
        val runningProject = runningJson?.let { bookedProject(it) }
        // Das laufende Projekt bleibt in der Liste, auch wenn es inzwischen
        // archiviert wurde – sonst gäbe es keinen Pause-Knopf.
        val active = projects.filter { it.first !in archived || (isRunning && it.first == runningProject) }

        val colors = s.optBoolean("projectColors", false) && projects.isNotEmpty()
        val colorMap = s.optJSONObject("projectColorMap")
        fun ownColor(id: String): Int {
            val c = colorMap?.optInt(id, -1) ?: -1
            return if (c in 0 until PROJECT_COLORS) c else fallbackColor(id)
        }

        // Gruppen: nur eingeschaltet; ein Projekt gehört zur ersten, die es
        // nennt.
        class Group(val id: String, val name: String, val color: Int, val members: List<String>, val shades: JSONObject?)
        val groups = ArrayList<Group>()
        val groupOf = HashMap<String, Group>()
        if (s.optBoolean("projectGrouping", false)) {
            val list = s.optJSONArray("projectGroups")
            if (list != null) for (i in 0 until list.length()) {
                val g = list.optJSONObject(i) ?: continue
                val id = g.optString("id").takeIf { it.isNotEmpty() } ?: continue
                if (groups.any { it.id == id }) continue
                val members = ArrayList<String>()
                g.optJSONArray("projects")?.let { m ->
                    for (j in 0 until m.length()) {
                        val p = m.optString(j)
                        if (p.isNotEmpty() && p !in members && p !in groupOf) members.add(p)
                    }
                }
                val c = if (g.has("color")) g.optInt("color", -1) else -1
                val group = Group(
                    id, g.optString("name"),
                    if (c in 0 until PROJECT_COLORS) c else fallbackColor(id),
                    members, g.optJSONObject("shades"),
                )
                groups.add(group)
                for (p in members) if (p in known) groupOf[p] = group
            }
        }

        fun row(id: String, name: String): ProjectRow {
            val g = groupOf[id]
            val shade = if (g == null) 0 else {
                val stored = g.shades?.optInt(id, -1) ?: -1
                if (stored in 0 until PROJECT_SHADES) stored else g.members.indexOf(id).coerceAtLeast(0) % PROJECT_SHADES
            }
            return ProjectRow(
                id, name,
                color = if (colors) g?.color ?: ownColor(id) else null,
                shade = shade,
                running = isRunning && runningProject == id,
            )
        }

        val rows = ArrayList<ProjectRow>()
        val defaultName = s.optString("defaultProjectName").takeIf { it.isNotEmpty() && !s.isNull("defaultProjectName") }
        rows.add(
            ProjectRow(
                null, defaultName ?: "Allgemein",
                accent = colors, running = isRunning && runningProject == null,
            )
        )
        for (p in active) if (p.first !in groupOf) rows.add(row(p.first, p.second))
        for (g in groups) {
            val members = active.filter { groupOf[it.first] === g }
            if (members.isEmpty()) continue
            rows.add(ProjectRow(null, g.name, header = true))
            for (p in members) rows.add(row(p.first, p.second))
        }
        return rows
    }

    /** Wie `fallbackProjectColor` in Dart (über UTF-16-Einheiten). */
    private fun fallbackColor(id: String): Int {
        var h = 0
        for (c in id) h = (h * 31 + c.code) and 0x3fffffff
        return h % PROJECT_COLORS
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
