package com.lotterfriends.antatime

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * Frage nach vergessenem Feierabend, wenn die Arbeitszeit ungewöhnlich lange
 * läuft. Ein Tipp öffnet die App, die eine Endzeit vorschlägt.
 *
 * Die Flutter-Seite übergibt je Tag, nach wie viel Arbeitszeit gefragt wird
 * (`forgottenReminderDays` in lib/forgotten_stop.dart); wann das ist, wird
 * hier nach jedem Start/Pause neu berechnet – wie `forgottenStop` in Dart.
 */
object ForgottenReminder {
    private const val PREFS_FILE = "antatime_forgotten_reminder"
    private const val KEY_DAYS = "days"
    private const val KEY_SNOOZED_UNTIL = "snoozedUntil"

    /** Zeitpunkt der Frage, die zuletzt gestellt wurde ([Due.at]). */
    private const val KEY_ASKED = "asked"
    private const val CHANNEL_ID = "reminder"
    const val NOTIFICATION_ID = 7
    const val ACTION_FIRE = "com.lotterfriends.antatime.FORGOTTEN_REMINDER"

    /** Ab dieser Unterbrechung zählt die Zeit neu (wie `forgottenBlockGap` in Dart). */
    private const val BLOCK_GAP_MS = 4 * 60 * 60_000L

    /** So lange läuft ein Abschnitt mindestens (wie `forgottenMinRunning` in Dart). */
    private const val MIN_RUNNING_MS = 60 * 60_000L

    private val timeFormat: DateTimeFormatter = DateTimeFormatter.ofPattern("HH:mm")

    /** Laufender Arbeitsblock: sein Beginn und die Arbeitszeit vor dem laufenden Abschnitt. */
    data class Block(val since: Instant, val runningSince: Instant, val workedBeforeMs: Long)

    /** Der laufende Abschnitt samt allem davor ohne längere Unterbrechung. */
    fun block(sessions: List<TrackingStore.Session>): Block? {
        val running = sessions.firstOrNull { it.end == null } ?: return null
        var since = running.start
        var worked = 0L
        val before = sessions
            .mapNotNull { s -> s.end?.let { s.start to it } }
            .filter { (_, end) -> !end.isAfter(running.start) }
            .sortedByDescending { (_, end) -> end }
        for ((start, end) in before) {
            if (since.toEpochMilli() - end.toEpochMilli() >= BLOCK_GAP_MS) break
            since = start
            worked += end.toEpochMilli() - start.toEpochMilli()
        }
        return Block(since, running.start, worked)
    }

    /** Wann beim Block [block] gefragt wird, in ms. */
    fun askAt(block: Block, thresholdMs: Long, snoozedUntil: Long): Long = maxOf(
        block.runningSince.toEpochMilli() + maxOf(thresholdMs - block.workedBeforeMs, MIN_RUNNING_MS),
        snoozedUntil,
    )

    /** Schwellen als `yyyy-MM-dd=ms` und „Läuft noch“ speichern und neu planen. */
    fun set(context: Context, days: List<String>, snoozedUntil: Long) {
        prefs(context).edit()
            .putString(KEY_DAYS, days.joinToString(","))
            .putLong(KEY_SNOOZED_UNTIL, snoozedUntil)
            .apply()
        schedule(context)
    }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_FILE, Context.MODE_PRIVATE)

    private data class Due(val since: Instant, val at: Long)

    private fun due(context: Context): Due? {
        val block = block(TrackingStore(context).sessions()) ?: return null
        val day = block.since.atZone(ZoneId.systemDefault()).toLocalDate().toString()
        val threshold = prefs(context).getString(KEY_DAYS, null)
            ?.split(",")
            ?.map { it.split("=") }
            ?.firstOrNull { it.size == 2 && it[0] == day }
            ?.get(1)?.toLongOrNull()
            ?: return null
        return Due(block.since, askAt(block, threshold, prefs(context).getLong(KEY_SNOOZED_UNTIL, 0L)))
    }

    /**
     * Alarm passend zum aktuellen Zustand stellen (oder entfernen); eine
     * überholte Frage verschwindet, eine verpasste (z. B. Gerät war aus)
     * wird nachgeholt.
     */
    fun schedule(context: Context) {
        val alarm = context.getSystemService(AlarmManager::class.java) ?: return
        val pending = fireIntent(context)
        val due = due(context)
        alarm.cancel(pending)
        if (due != null && due.at <= System.currentTimeMillis()) {
            ask(context, due)
            return
        }
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
        if (due == null) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarm.canScheduleExactAlarms()) {
            alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due.at, pending)
        } else {
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due.at, pending)
        }
    }

    private fun fireIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            70,
            Intent(context, ReminderReceiver::class.java).setAction(ACTION_FIRE),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    /** Wird zum geplanten Zeitpunkt ausgelöst. */
    fun fire(context: Context) {
        val due = due(context)
        // Kleine Toleranz, falls der Alarm minimal zu früh kommt.
        if (due != null && due.at <= System.currentTimeMillis() + 5_000) {
            ask(context, due)
        } else {
            schedule(context)
        }
    }

    /** Fragt je Zeitpunkt nur einmal. */
    private fun ask(context: Context, due: Due) {
        if (prefs(context).getLong(KEY_ASKED, 0L) == due.at) return
        prefs(context).edit().putLong(KEY_ASKED, due.at).apply()
        show(context, due.since)
    }

    private fun show(context: Context, since: Instant) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        ensureChannel(context)
        val openApp = PendingIntent.getActivity(
            context,
            71,
            Intent(context, MainActivity::class.java)
                .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val time = since.atZone(ZoneId.systemDefault()).format(timeFormat)
        val text = "Die Arbeitszeit von $time Uhr läuft noch – tippen, um eine Endzeit zu übernehmen."
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_running)
            .setColor(ContextCompat.getColor(context, R.color.notification_accent))
            .setContentTitle("Feierabend vergessen?")
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(openApp)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .build()
        try {
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, notification)
        } catch (e: SecurityException) {
            // Berechtigung fehlt – nichts anzeigen.
        }
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Erinnerung", NotificationManager.IMPORTANCE_DEFAULT)
                .apply { description = "Erinnerungen zur Zeiterfassung" },
        )
    }
}
