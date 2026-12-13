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

/**
 * Benachrichtigung, sobald in dieser Woche (Montag bis Sonntag) die
 * Wochenstunden erreicht sind.
 *
 * Wie [TargetReminder], nur je Woche: Die Flutter-Seite übergibt die
 * Soll-Zeiten der nächsten Wochen (ohne Feiertage/Abwesenheiten, siehe
 * `weekTargetReminderWeeks` in lib/reminder.dart), Schlüssel ist der Montag.
 *
 * Sind zur selben Zeit auch die Tagesstunden erreicht ([together]), gibt es
 * statt zweier Benachrichtigungen diese eine für beides.
 */
object WeekTargetReminder {
    private const val PREFS_FILE = "antatime_week_target_reminder"
    private const val KEY_TARGETS = "targets"
    private const val CHANNEL_ID = "reminder"
    const val NOTIFICATION_ID = 5
    const val ACTION_FIRE = "com.lotterfriends.antatime.WEEK_TARGET_REMINDER"

    /** Soll-Zeiten als `yyyy-MM-dd=ms` speichern und neu planen. */
    fun setTargets(context: Context, targets: List<String>) {
        prefs(context).edit().putString(KEY_TARGETS, targets.joinToString(",")).apply()
        schedule(context)
    }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_FILE, Context.MODE_PRIVATE)

    /** Soll-Zeit dieser Woche in ms, falls erinnert werden soll. */
    private fun targetWeekMs(context: Context): Long? {
        val monday = TrackingStore(context).weekStart().toString()
        return prefs(context).getString(KEY_TARGETS, null)
            ?.split(",")
            ?.map { it.split("=") }
            ?.firstOrNull { it.size == 2 && it[0] == monday }
            ?.get(1)?.toLongOrNull()
            ?.takeIf { it > 0 }
    }

    /**
     * Werden Tages- und Wochenstunden zur selben Zeit erreicht (höchstens
     * eine Minute auseinander, wie `targetsCoincide` in lib/reminder.dart)?
     * Verglichen wird die jeweils fehlende Zeit – das stimmt auch, wenn ein
     * Alarm verspätet kommt.
     */
    fun together(context: Context): Boolean {
        val week = targetWeekMs(context) ?: return false
        val day = TargetReminder.remainingMs(context) ?: return false
        val store = TrackingStore(context)
        if (store.running() == null) return false
        return kotlin.math.abs(day - store.msUntilWeekReaches(week)) < 60_000
    }

    /** Alarm passend zum aktuellen Zustand stellen (oder entfernen). */
    fun schedule(context: Context) {
        val alarm = context.getSystemService(AlarmManager::class.java) ?: return
        val pending = fireIntent(context)
        alarm.cancel(pending)
        val target = targetWeekMs(context) ?: return
        val store = TrackingStore(context)
        if (store.running() == null) return
        val now = System.currentTimeMillis()
        val remaining = store.msUntilWeekReaches(target)
        if (remaining <= 0) return
        val at = now + remaining
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarm.canScheduleExactAlarms()) {
            alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
        } else {
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
        }
    }

    private fun fireIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            40,
            Intent(context, ReminderReceiver::class.java).setAction(ACTION_FIRE),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    /** Wird zum geplanten Zeitpunkt ausgelöst. */
    fun fire(context: Context) {
        val target = targetWeekMs(context)
        val store = TrackingStore(context)
        // Kleine Toleranz, falls der Alarm minimal zu früh kommt.
        if (target != null && store.running() != null &&
            store.workedWeekMs() >= target - 5_000
        ) {
            show(context, target)
        } else {
            schedule(context)
        }
    }

    fun cancelShown(context: Context) {
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    private fun show(context: Context, targetMs: Long) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        ensureChannel(context)
        val openApp = PendingIntent.getActivity(
            context,
            41,
            Intent(context, MainActivity::class.java)
                .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val stop = PendingIntent.getBroadcast(
            context,
            42,
            Intent(context, NotificationActionReceiver::class.java)
                .setAction(NotificationActionReceiver.ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val hours = TargetReminder.hours(targetMs)
        val day = if (together(context)) TargetReminder.targetTodayText(context) else null
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_running)
            .setColor(ContextCompat.getColor(context, R.color.notification_accent))
            .setContentTitle(
                if (day != null) "Tages- und Wochenstunden erreicht" else "Wochenstunden erreicht",
            )
            .setContentText(
                if (day != null) "Heute $day h und diese Woche $hours h gearbeitet – Feierabend?"
                else "Diese Woche $hours h gearbeitet – Feierabend?",
            )
            .setContentIntent(openApp)
            .addAction(R.drawable.ic_action_stop, "Feierabend", stop)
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
