package com.lotterfriends.antatime

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import java.time.Instant

/**
 * Zeit-Widget auf dem Startbildschirm: nur die Arbeitszeit von heute als
 * Live-Uhr – ohne Start/Pause, ohne Zustand. Ein Tipp öffnet die App.
 * An einem freien Tag ohne Buchung (siehe [FreeDays]) Bild und Name des
 * Tags statt der Uhr.
 *
 * Gezeichnet und getaktet (Mitternacht, Ende eines Stillstands) wird
 * gemeinsam mit [TrackingWidget] über [TrackingWidget.refresh], damit
 * beide immer dieselbe Zeit zeigen.
 */
class TimeWidget : AppWidgetProvider() {
    companion object {
        fun update(
            context: Context,
            manager: AppWidgetManager,
            ids: IntArray,
            store: TrackingStore,
            now: Instant,
            standstill: Long,
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_time)
            val free = FreeDays.showToday(context, store)
            if (free != null) {
                // Freier Tag ohne Buchung: Bild und Name statt der Uhr.
                views.setViewVisibility(R.id.widget_time, View.GONE)
                views.setViewVisibility(R.id.widget_time_text, View.GONE)
                views.setViewVisibility(R.id.widget_time_free, View.VISIBLE)
                FreeDays.apply(views, free, R.id.widget_time_free_icon, R.id.widget_time_free_label)
            } else {
                // Android wendet Änderungen auf die bestehende Ansicht an
                // (gleiches Layout): den freien Tag wieder ausblenden; die
                // Uhr blendet TodayClock ein.
                views.setViewVisibility(R.id.widget_time_free, View.GONE)
                // Während fehlende Pause abgezogen wird, steht die Zeit still.
                TodayClock.apply(
                    views,
                    R.id.widget_time,
                    R.id.widget_time_text,
                    store.workedTodayMs(now),
                    TodayClock.ticks(store.running() != null, standstill),
                )
            }
            views.setOnClickPendingIntent(
                R.id.widget_time_root,
                PendingIntent.getActivity(
                    context,
                    65,
                    Intent(context, MainActivity::class.java)
                        .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
            manager.updateAppWidget(ids, views)
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        TrackingWidget.refresh(context)

    // Ist das letzte abgelegt, braucht es den Tick um Mitternacht nicht mehr.
    override fun onDisabled(context: Context) = TrackingWidget.refresh(context)
}
