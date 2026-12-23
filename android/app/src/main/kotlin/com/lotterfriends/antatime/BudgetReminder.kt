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
import org.json.JSONObject

/**
 * Benachrichtigung, sobald das Stundenbudget des laufenden Projekts fast
 * verbraucht ist.
 *
 * Wie [TargetReminder]: Die Flutter-Seite übergibt die Budgets (siehe
 * `budgetReminders` in lib/project_budget.dart), geplant wird hier – auch
 * nach Start, Pause und Projektwechsel bei geschlossener App.
 */
object BudgetReminder {
    private const val PREFS_FILE = "antatime_budget_reminder"
    private const val KEY_BUDGETS = "budgets"
    private const val CHANNEL_ID = "reminder"
    private const val NOTIFICATION_ID = 17
    const val ACTION_FIRE = "com.lotterfriends.antatime.BUDGET_REMINDER"

    /** Budget eines Projekts in ms (Bedeutung siehe `budgetReminders`). */
    private class Budget(val projectId: String, val totalMs: Long, val warnMs: Long, val deductedMs: Long)

    /** Budgets als JSON speichern und neu planen. */
    fun setBudgets(context: Context, json: String?) {
        prefs(context).edit().putString(KEY_BUDGETS, json).apply()
        schedule(context)
    }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_FILE, Context.MODE_PRIVATE)

    /** Budget des laufenden Projekts, falls es eins hat. */
    private fun runningBudget(context: Context, store: TrackingStore): Budget? {
        val json = prefs(context).getString(KEY_BUDGETS, null) ?: return null
        return try {
            val budgets = JSONObject(json)
            if (budgets.length() == 0) return null
            val id = store.runningProjectId() ?: return null
            val o = budgets.optJSONObject(id) ?: return null
            Budget(id, o.getLong("budget"), o.getLong("warn"), o.getLong("deducted"))
        } catch (e: Exception) {
            null
        }
    }

    /** So viel Arbeitszeit fehlt noch bis zur Warnung (≤ 0: schon erreicht). */
    private fun missingMs(store: TrackingStore, budget: Budget): Long =
        budget.warnMs - (store.projectGrossMs(budget.projectId) - budget.deductedMs)

    /** Alarm passend zum aktuellen Zustand stellen (oder entfernen). */
    fun schedule(context: Context) {
        val alarm = context.getSystemService(AlarmManager::class.java) ?: return
        val pending = fireIntent(context)
        alarm.cancel(pending)
        val store = TrackingStore(context)
        val budget = runningBudget(context, store) ?: return
        val missing = missingMs(store, budget)
        if (missing <= 0) return
        // Mit Pausenabzug wächst die Arbeitszeit nicht gleichmäßig.
        val at = System.currentTimeMillis() +
            store.msUntilTodayReaches(store.workedTodayMs() + missing)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarm.canScheduleExactAlarms()) {
            alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
        } else {
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
        }
    }

    private fun fireIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            170,
            Intent(context, ReminderReceiver::class.java).setAction(ACTION_FIRE),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    /** Wird zum geplanten Zeitpunkt ausgelöst. */
    fun fire(context: Context) {
        val store = TrackingStore(context)
        val budget = runningBudget(context, store) ?: return
        // Kleine Toleranz, falls der Alarm minimal zu früh kommt.
        if (missingMs(store, budget) <= 5_000) {
            show(context, store.projectName(budget.projectId) ?: return, budget)
        } else {
            schedule(context)
        }
    }

    private fun show(context: Context, name: String, budget: Budget) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        ensureChannel(context)
        val openApp = PendingIntent.getActivity(
            context,
            171,
            Intent(context, MainActivity::class.java)
                .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val text = "„$name“: ${hours(budget.warnMs)} von ${hours(budget.totalMs)} Stunden verbraucht"
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_running)
            .setColor(ContextCompat.getColor(context, R.color.notification_accent))
            .setContentTitle("Stundenbudget fast verbraucht")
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

    /** Volle Stunden ohne Minuten, wie `formatBudgetHours` in Dart. */
    private fun hours(ms: Long): String =
        if (ms / 60_000 % 60 == 0L) "${ms / 3_600_000}" else TargetReminder.hours(ms)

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
