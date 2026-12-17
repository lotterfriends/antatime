package com.lotterfriends.antatime

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import java.time.Instant

/**
 * Steuer-Benachrichtigung mit eigenem Layout:
 * - laufend: Uhr-Symbol mit Pfeil in der Statusleiste (auf Wunsch drehend, siehe
 *   [TrackingStore.animatedIcon]), „Derzeit“ und „Heute“ als Live-Uhr
 * - pausiert: Stoppuhr mit Pause-Symbol, Pausendauer läuft mit
 * - Aktionen als Symbole: Start/Pause und Feierabend (Stop)
 */
object TrackingNotification {
    // Eigener Kanal mit Standard-Wichtigkeit (aber ohne Ton/Vibration): Nur so
    // erscheint das Symbol in der Statusleiste. Kanäle mit niedriger
    // Wichtigkeit landen unter „Lautlos“ und Android blendet deren Symbole
    // standardmäßig aus. Die Wichtigkeit eines bestehenden Kanals lässt sich
    // nicht ändern, daher eine neue ID; der alte Kanal wird entfernt.
    private const val CHANNEL_ID = "tracking_status"
    private const val OLD_CHANNEL_ID = "tracking"
    const val NOTIFICATION_ID = 1

    private const val PREFS_FILE = "antatime_tracking_notification"
    private const val KEY_WINDOWS = "windows"
    const val ACTION_WINDOW = "com.lotterfriends.antatime.NOTIFICATION_WINDOW"

    /**
     * Sichtbar, solange die Arbeitszeit läuft – sonst nur an Arbeitstagen im
     * eingestellten Zeitraum ([inWindow]) und nicht mehr nach „Feierabend“.
     */
    private fun visible(context: Context, store: TrackingStore): Boolean =
        store.showNotification() &&
            (store.running() != null || (!store.stoppedToday() && inWindow(context)))

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_FILE, Context.MODE_PRIVATE)

    /**
     * Zeiträume als `startMs-endMs` speichern, in denen die Benachrichtigung
     * auch ohne laufende Arbeitszeit erscheint (Arbeitstage ohne
     * Feiertag/Abwesenheit, siehe `notificationWindows` in lib/reminder.dart),
     * und den Alarm für den nächsten Beginn bzw. das nächste Ende stellen.
     */
    fun setWindows(context: Context, windows: List<String>) {
        prefs(context).edit().putString(KEY_WINDOWS, windows.joinToString(",")).apply()
        scheduleWindow(context)
    }

    /** Gespeicherte Zeiträume – `null`, solange die App noch keine übergeben hat. */
    private fun windows(context: Context): List<Pair<Long, Long>>? =
        prefs(context).getString(KEY_WINDOWS, null)
            ?.split(",")
            ?.mapNotNull {
                val p = it.split("-")
                val start = p.getOrNull(0)?.toLongOrNull()
                val end = p.getOrNull(1)?.toLongOrNull()
                if (p.size == 2 && start != null && end != null) start to end else null
            }

    /** Liegt jetzt in einem Zeitraum? Ohne übergebene Zeiträume (nach einem Update) wie bisher immer. */
    private fun inWindow(context: Context): Boolean {
        val now = System.currentTimeMillis()
        return windows(context)?.any { now >= it.first && now < it.second } ?: true
    }

    /** Alarm zum nächsten Beginn oder Ende eines Zeitraums: Dann wird ein- bzw. ausgeblendet. */
    fun scheduleWindow(context: Context) {
        val alarm = context.getSystemService(AlarmManager::class.java) ?: return
        val pending = PendingIntent.getBroadcast(
            context,
            50,
            Intent(context, ReminderReceiver::class.java).setAction(ACTION_WINDOW),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        alarm.cancel(pending)
        val now = System.currentTimeMillis()
        val next = windows(context)
            ?.flatMap { listOf(it.first, it.second) }
            ?.filter { it > now }
            ?.minOrNull()
            ?: return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarm.canScheduleExactAlarms()) {
            alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, pending)
        } else {
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, pending)
        }
    }

    /**
     * Steht die Arbeitszeit von heute wegen Pausenabzug still (siehe
     * [TrackingStore.todayStandstillMs]), danach neu anzeigen, damit die Uhr
     * weiterläuft.
     */
    private fun scheduleStandstillEnd(context: Context, standstillMs: Long) {
        val alarm = context.getSystemService(AlarmManager::class.java) ?: return
        val pending = PendingIntent.getBroadcast(
            context,
            51,
            Intent(context, ReminderReceiver::class.java).setAction(ACTION_WINDOW),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        alarm.cancel(pending)
        if (standstillMs <= 0) return
        val at = System.currentTimeMillis() + standstillMs
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarm.canScheduleExactAlarms()) {
            alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
        } else {
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
        }
    }

    /** Beginn oder Ende eines Zeitraums erreicht. */
    fun onWindowAlarm(context: Context) {
        refresh(context)
        scheduleWindow(context)
    }

    private fun permitted(context: Context): Boolean =
        Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED

    /**
     * Zeigt/aktualisiert die Benachrichtigung passend zum gespeicherten
     * Zustand. Mit aktivem Hintergrund-Sync ist sie zugleich die
     * Benachrichtigung von [SyncKeepAliveService], der dann mitläuft.
     */
    fun refresh(context: Context) {
        // Widget und Kachel in den Schnelleinstellungen hängen am selben Zustand.
        TrackingWidget.refresh(context)
        ProjectsWidget.refresh(context)
        TrackingTile.refresh(context)
        if (!visible(context, TrackingStore(context))) {
            cancel(context)
            return
        }
        val notification = build(context)
        if (notification == null) {
            // Keine Berechtigung: auch keinen Service mit unsichtbarer Benachrichtigung.
            SyncKeepAliveService.stop(removeNotification = true)
            return
        }
        if (BackgroundSync.isActive(context)) {
            if (!SyncKeepAliveService.isRunning && !SyncKeepAliveService.start(context)) {
                // Aus dem Hintergrund verweigert: wenigstens einmal abgleichen.
                BackgroundSync.syncSoon(context)
            }
        } else {
            SyncKeepAliveService.stop(removeNotification = false)
        }
        try {
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, notification)
        } catch (e: SecurityException) {
            // Berechtigung fehlt – nichts anzeigen.
        }
    }

    /** Die Benachrichtigung zum aktuellen Zustand, `null` wenn keine angezeigt werden soll. */
    fun build(context: Context): Notification? {
        val store = TrackingStore(context)
        val running = store.running()
        if (!visible(context, store) || !permitted(context)) return null
        ensureChannel(context)

        val now = Instant.now()
        val elapsedNow = SystemClock.elapsedRealtime()
        val workedToday = store.workedTodayMs(now)
        val standstill = store.todayStandstillMs(now)
        scheduleStandstillEnd(context, standstill)
        val isRunning = running != null

        fun views(layout: Int): RemoteViews {
            val v = RemoteViews(context.packageName, layout)
            if (running != null) {
                val current = now.toEpochMilli() - running.start.toEpochMilli()
                v.setViewVisibility(R.id.current_chrono, View.VISIBLE)
                v.setViewVisibility(R.id.current_text, View.GONE)
                v.setChronometer(R.id.current_chrono, elapsedNow - current, "Derzeit: %s", true)
            } else {
                val lastEnd = store.lastEndToday()
                if (lastEnd != null) {
                    val pause = now.toEpochMilli() - lastEnd.toEpochMilli()
                    v.setViewVisibility(R.id.current_chrono, View.VISIBLE)
                    v.setViewVisibility(R.id.current_text, View.GONE)
                    v.setChronometer(R.id.current_chrono, elapsedNow - pause, "Pause: %s", true)
                } else {
                    v.setViewVisibility(R.id.current_chrono, View.GONE)
                    v.setViewVisibility(R.id.current_text, View.VISIBLE)
                    v.setTextViewText(R.id.current_text, "Bereit")
                }
            }
            // Während fehlende Pause abgezogen wird, steht die Zeit still.
            TodayClock.apply(
                v,
                R.id.today_chrono,
                R.id.today_text,
                workedToday,
                TodayClock.ticks(isRunning, standstill),
                "Heute: %s",
            )

            v.setImageViewResource(
                R.id.btn_toggle,
                if (isRunning) R.drawable.ic_action_pause else R.drawable.ic_action_play,
            )
            v.setContentDescription(R.id.btn_toggle, if (isRunning) "Pause" else "Start")
            v.setOnClickPendingIntent(
                R.id.btn_toggle,
                actionIntent(context, NotificationActionReceiver.ACTION_TOGGLE, 1),
            )
            v.setOnClickPendingIntent(
                R.id.btn_stop,
                actionIntent(context, NotificationActionReceiver.ACTION_STOP, 2),
            )
            return v
        }

        val openApp = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java)
                .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        return NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(
                when {
                    !isRunning -> R.drawable.ic_stat_paused
                    store.animatedIcon() -> R.drawable.ic_stat_running_anim
                    else -> R.drawable.ic_stat_running
                }
            )
            .setColor(ContextCompat.getColor(context, R.color.notification_accent))
            .setSubText(if (isRunning) "Arbeitszeit läuft" else "Pausiert")
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setCustomContentView(views(R.layout.notification_tracking_small))
            .setCustomBigContentView(views(R.layout.notification_tracking_big))
            .setContentIntent(openApp)
            .setOngoing(isRunning)
            .setAutoCancel(false)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(NotificationCompat.CATEGORY_STOPWATCH)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build()
    }

    /** Nur für den Fall, dass der Service ohne anzuzeigende Benachrichtigung startet. */
    fun placeholder(context: Context): Notification {
        ensureChannel(context)
        return NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_paused)
            .setContentTitle("AnTaTime")
            .setSilent(true)
            .build()
    }

    fun cancel(context: Context) {
        SyncKeepAliveService.stop(removeNotification = true)
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    private fun actionIntent(context: Context, action: String, requestCode: Int): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            requestCode,
            Intent(context, NotificationActionReceiver::class.java).setAction(action),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(OLD_CHANNEL_ID) != null) {
            manager.deleteNotificationChannel(OLD_CHANNEL_ID)
        }
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Zeiterfassung", NotificationManager.IMPORTANCE_DEFAULT)
                .apply {
                    description = "Start/Pause der Arbeitszeit"
                    setShowBadge(false)
                    setSound(null, null)
                    enableVibration(false)
                    enableLights(false)
                },
        )
    }
}
