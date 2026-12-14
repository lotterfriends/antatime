package com.lotterfriends.antatime

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.widget.RemoteViews
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * Widget auf dem Startbildschirm: die Arbeitszeit von heute als Live-Uhr
 * und ein Knopf für Start/Pause – wie die Steuer-Benachrichtigung, aber
 * unabhängig davon, ob diese angezeigt wird.
 *
 * Der Knopf geht über [NotificationActionReceiver] und wirkt damit auch bei
 * geschlossener App. Neu gezeichnet wird bei jeder Änderung des Zustands
 * (über [TrackingNotification.refresh]), um Mitternacht und am Ende eines
 * Stillstands durch Pausenabzug (siehe [TrackingStore.todayStandstillMs]).
 */
class TrackingWidget : AppWidgetProvider() {
    companion object {
        private const val ACTION_TICK = "com.lotterfriends.antatime.WIDGET_TICK"

        private val clock: DateTimeFormatter = DateTimeFormatter.ofPattern("H:mm")

        /** Zeichnet alle Widgets neu (nichts zu tun, wenn keins abgelegt ist). */
        fun refresh(context: Context) {
            val app = context.applicationContext
            val manager = AppWidgetManager.getInstance(app) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(app, TrackingWidget::class.java))
            if (ids.isEmpty()) {
                cancelTick(app)
                return
            }
            update(app, manager, ids)
        }

        private fun update(context: Context, manager: AppWidgetManager, ids: IntArray) {
            val store = TrackingStore(context)
            val now = Instant.now()
            val running = store.running()
            val worked = store.workedTodayMs(now)
            val standstill = store.todayStandstillMs(now)
            val zone = ZoneId.systemDefault()

            val views = RemoteViews(context.packageName, R.layout.widget_tracking)
            // Während fehlende Pause abgezogen wird, steht die Zeit still.
            views.setChronometer(
                R.id.widget_today,
                SystemClock.elapsedRealtime() - worked,
                null,
                running != null && standstill == 0L,
            )
            val status = when {
                running != null -> "Läuft seit ${clock.format(LocalDateTime.ofInstant(running.start, zone))}"
                else -> store.lastEndToday()
                    ?.let { "Pause seit ${clock.format(LocalDateTime.ofInstant(it, zone))}" }
                    ?: "Bereit"
            }
            views.setTextViewText(R.id.widget_status, status)
            views.setImageViewResource(
                R.id.widget_toggle,
                if (running != null) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
            )
            views.setContentDescription(R.id.widget_toggle, if (running != null) "Pause" else "Start")
            views.setOnClickPendingIntent(
                R.id.widget_toggle,
                PendingIntent.getBroadcast(
                    context,
                    60,
                    Intent(context, NotificationActionReceiver::class.java)
                        .setAction(NotificationActionReceiver.ACTION_TOGGLE),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
            views.setOnClickPendingIntent(
                R.id.widget_root,
                PendingIntent.getActivity(
                    context,
                    61,
                    Intent(context, MainActivity::class.java)
                        .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
            manager.updateAppWidget(ids, views)
            scheduleTick(context, now, standstill, zone)
        }

        private fun tickIntent(context: Context): PendingIntent =
            PendingIntent.getBroadcast(
                context,
                62,
                Intent(context, TrackingWidget::class.java).setAction(ACTION_TICK),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )

        /**
         * Nächstes Neuzeichnen: um Mitternacht (die Zeit von heute beginnt
         * neu) oder früher, wenn ein Stillstand endet. Ungenau und ohne
         * Wecken – auf dem dunklen Bildschirm sieht es ohnehin niemand.
         */
        private fun scheduleTick(context: Context, now: Instant, standstillMs: Long, zone: ZoneId) {
            val alarm = context.getSystemService(AlarmManager::class.java) ?: return
            val midnight = LocalDate.now(zone).plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli() + 1_000
            val at = if (standstillMs > 0) minOf(midnight, now.toEpochMilli() + standstillMs) else midnight
            val pending = tickIntent(context)
            alarm.cancel(pending)
            alarm.setAndAllowWhileIdle(AlarmManager.RTC, at, pending)
        }

        private fun cancelTick(context: Context) {
            context.getSystemService(AlarmManager::class.java)?.cancel(tickIntent(context))
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        update(context.applicationContext, manager, ids)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_TICK) {
            refresh(context)
            return
        }
        super.onReceive(context, intent)
    }

    override fun onDisabled(context: Context) = cancelTick(context.applicationContext)
}
