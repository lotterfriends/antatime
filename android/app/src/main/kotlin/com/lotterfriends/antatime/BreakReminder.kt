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
 * Erinnerung an das Ende der Pause (Einstellung „Erinnerung am Ende der
 * Pause“, nur dieses Gerät).
 *
 * Beginnt eine Pause im eingestellten Zeitraum (Standard 12:00–13:00), wird
 * nach der eingestellten Länge (Standard 30 Minuten) benachrichtigt – mit
 * „Weiterarbeiten“. Rechnet wie `breakReminderAt` in lib/reminder.dart und
 * liest Einstellungen und Arbeitszeiten selbst, damit es auch nach einer
 * Pause über die Benachrichtigung bei geschlossener App klappt.
 */
object BreakReminder {
    private const val CHANNEL_ID = "reminder"
    const val NOTIFICATION_ID = 4
    const val ACTION_FIRE = "com.lotterfriends.antatime.BREAK_REMINDER"

    private val timeFormat: DateTimeFormatter = DateTimeFormatter.ofPattern("HH:mm")

    /** Beginn der Pause und Zeitpunkt der Erinnerung (ms), falls erinnert werden soll. */
    private data class Due(val pause: Instant, val at: Long, val minutes: Int)

    private fun due(context: Context): Due? {
        val store = TrackingStore(context)
        val s = store.settings()
        if (!s.optBoolean("breakReminder", false)) return null
        val length = s.optInt("breakReminderLength", 30)
        if (length <= 0 || store.running() != null || store.stoppedToday()) return null
        val pause = store.lastEndToday() ?: return null
        val time = pause.atZone(ZoneId.systemDefault()).toLocalTime()
        val minute = time.hour * 60 + time.minute
        if (minute < s.optInt("breakReminderFrom", 12 * 60) ||
            minute > s.optInt("breakReminderUntil", 13 * 60)
        ) {
            return null
        }
        // Die automatische Pause wird von selbst fortgesetzt.
        if (s.optBoolean("autoBreak", false) &&
            minute == s.optInt("autoBreakMinutes", 12 * 60) && time.second == 0
        ) {
            return null
        }
        return Due(pause, pause.toEpochMilli() + length * 60_000L, length)
    }

    /**
     * Alarm passend zum aktuellen Zustand stellen (oder entfernen). Ist
     * nicht mehr zu erinnern (weitergearbeitet, Feierabend, ausgeschaltet),
     * verschwindet auch eine bereits angezeigte Erinnerung.
     */
    fun schedule(context: Context) {
        val alarm = context.getSystemService(AlarmManager::class.java) ?: return
        val pending = fireIntent(context)
        alarm.cancel(pending)
        val due = due(context)
        if (due == null) {
            cancelShown(context)
            return
        }
        // Schon fällig: angezeigt (oder verpasst) – nicht erneut.
        if (due.at <= System.currentTimeMillis()) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarm.canScheduleExactAlarms()) {
            alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due.at, pending)
        } else {
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due.at, pending)
        }
    }

    private fun fireIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            30,
            Intent(context, ReminderReceiver::class.java).setAction(ACTION_FIRE),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    /** Wird zum geplanten Zeitpunkt ausgelöst. */
    fun fire(context: Context) {
        val due = due(context)
        // Kleine Toleranz, falls der Alarm minimal zu früh kommt.
        if (due != null && due.at <= System.currentTimeMillis() + 5_000) {
            show(context, due)
        } else {
            schedule(context)
        }
    }

    fun cancelShown(context: Context) {
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    private fun show(context: Context, due: Due) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        ensureChannel(context)
        val openApp = PendingIntent.getActivity(
            context,
            31,
            Intent(context, MainActivity::class.java)
                .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val start = PendingIntent.getBroadcast(
            context,
            32,
            Intent(context, NotificationActionReceiver::class.java)
                .setAction(NotificationActionReceiver.ACTION_START),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val since = due.pause.atZone(ZoneId.systemDefault()).format(timeFormat)
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_paused)
            .setColor(ContextCompat.getColor(context, R.color.notification_accent))
            .setContentTitle("Pause vorbei")
            .setContentText("${due.minutes} Minuten Pause seit $since Uhr – weiterarbeiten?")
            .setContentIntent(openApp)
            .addAction(R.drawable.ic_action_play, "Weiterarbeiten", start)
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
