package com.lotterfriends.antatime

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * Widget auf dem Startbildschirm: die Arbeitszeit von heute als Live-Uhr
 * und ein Knopf für Start/Pause – wie die Steuer-Benachrichtigung, aber
 * unabhängig davon, ob diese angezeigt wird.
 *
 * Der Knopf geht über [NotificationActionReceiver] und wirkt damit auch bei
 * geschlossener App. Neu gezeichnet wird bei jeder Änderung des Zustands
 * (über [TrackingNotification.refresh]), um Mitternacht und am Ende eines
 * Stillstands durch Pausenabzug (siehe [TrackingStore.todayStandstillMs]).
 *
 * An einem freien Tag ohne Buchung (siehe [FreeDays]) zeigt es statt Uhr
 * und Knopf ein Bild, den Namen des Tags und einen Gruß.
 */
class TrackingWidget : AppWidgetProvider() {
    companion object {
        private const val ACTION_TICK = "com.lotterfriends.antatime.WIDGET_TICK"

        /**
         * Zeichnet alle Widgets neu – dieses und das reine Zeit-Widget
         * ([TimeWidget]); nichts zu tun, wenn keins abgelegt ist.
         */
        fun refresh(context: Context) {
            val app = context.applicationContext
            val manager = AppWidgetManager.getInstance(app) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(app, TrackingWidget::class.java))
            val timeIds = manager.getAppWidgetIds(ComponentName(app, TimeWidget::class.java))
            if (ids.isEmpty() && timeIds.isEmpty()) {
                // Das Projekt-Widget braucht den Tick um Mitternacht auch
                // allein (sein Stand „Pause seit …“ gilt nur für heute).
                if (ProjectsWidget.hasWidgets(app)) {
                    scheduleTick(app, Instant.now(), 0L, ZoneId.systemDefault())
                } else {
                    cancelTick(app)
                }
                return
            }
            val store = TrackingStore(app)
            val now = Instant.now()
            val standstill = store.todayStandstillMs(now)
            if (ids.isNotEmpty()) update(app, manager, ids, store, now, standstill)
            if (timeIds.isNotEmpty()) TimeWidget.update(app, manager, timeIds, store, now, standstill)
            scheduleTick(app, now, standstill, ZoneId.systemDefault())
        }

        private fun update(
            context: Context,
            manager: AppWidgetManager,
            ids: IntArray,
            store: TrackingStore,
            now: Instant,
            standstill: Long,
        ) {
            val running = store.running()
            val worked = store.workedTodayMs(now)

            val views = RemoteViews(context.packageName, R.layout.widget_tracking)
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
            // Freier Tag ohne Buchung: Bild und Gruß statt Uhr und Knopf.
            val free = FreeDays.showToday(context, store)
            if (free != null) {
                views.setViewVisibility(R.id.widget_content, View.GONE)
                views.setViewVisibility(R.id.widget_toggle, View.GONE)
                views.setViewVisibility(R.id.widget_free, View.VISIBLE)
                FreeDays.apply(views, free, R.id.widget_free_icon, R.id.widget_free_label, R.id.widget_free_wish)
                manager.updateAppWidget(ids, views)
                return
            }
            // Android wendet Änderungen auf die bestehende Ansicht an (gleiches
            // Layout), daher den freien Tag ausdrücklich wieder ausblenden.
            views.setViewVisibility(R.id.widget_free, View.GONE)
            views.setViewVisibility(R.id.widget_content, View.VISIBLE)
            views.setViewVisibility(R.id.widget_toggle, View.VISIBLE)
            // Während fehlende Pause abgezogen wird, steht die Zeit still.
            TodayClock.apply(
                views,
                R.id.widget_today,
                R.id.widget_today_text,
                worked,
                TodayClock.ticks(running != null, standstill),
            )
            views.setTextViewText(R.id.widget_status, store.statusText(now))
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
            manager.updateAppWidget(ids, views)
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

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = refresh(context)

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_TICK) {
            refresh(context)
            ProjectsWidget.refresh(context)
            return
        }
        super.onReceive(context, intent)
    }

    override fun onDisabled(context: Context) = refresh(context)
}
