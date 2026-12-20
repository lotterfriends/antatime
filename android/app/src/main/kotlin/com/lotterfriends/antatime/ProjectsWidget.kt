package com.lotterfriends.antatime

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import java.time.Instant

/**
 * Widget auf dem Startbildschirm: die Projekte, die zur Wahl stehen (alle
 * nicht archivierten, gegliedert wie in der App), jedes mit einem Knopf –
 * Start in diesem Projekt bzw., läuft schon eine Arbeitszeit, Wechsel
 * dorthin. Am laufenden Projekt pausiert der Knopf. An einem freien Tag
 * ohne Buchung (siehe [FreeDays]) statt der Liste ein Bild und ein Gruß.
 *
 * Die Knöpfe gehen über [NotificationActionReceiver] und wirken damit auch
 * bei geschlossener App. Neu gezeichnet wird bei jeder Änderung des Zustands
 * ([TrackingNotification.refresh]) und wenn die App Projekte ändert
 * (`refreshProjects`, siehe [AppEngine]).
 */
class ProjectsWidget : AppWidgetProvider() {
    companion object {
        /**
         * Stufe der Zeile in `widget_project_dots.xml`: Schattierung × 6 +
         * Platz der Palette (wie lib/widgets/project_color.dart), 18 = die
         * Grundfarbe der App; `null` = ohne Farbpunkt. Die Farben selbst
         * sind Ressourcen (hell/dunkel) und folgen so dem Farbschema des
         * Startbildschirms.
         */
        fun dotLevel(row: TrackingStore.ProjectRow): Int? {
            if (row.accent) return TrackingStore.PROJECT_SHADES * TrackingStore.PROJECT_COLORS
            val c = row.color ?: return null
            return (row.shade % TrackingStore.PROJECT_SHADES) * TrackingStore.PROJECT_COLORS +
                c % TrackingStore.PROJECT_COLORS
        }

        fun hasWidgets(context: Context): Boolean {
            val manager = AppWidgetManager.getInstance(context) ?: return false
            return manager.getAppWidgetIds(ComponentName(context, ProjectsWidget::class.java)).isNotEmpty()
        }

        /** Zeichnet alle Projekt-Widgets neu (nichts zu tun, wenn keins abgelegt ist). */
        fun refresh(context: Context) {
            val app = context.applicationContext
            val manager = AppWidgetManager.getInstance(app) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(app, ProjectsWidget::class.java))
            if (ids.isEmpty()) return
            update(app, manager, ids)
        }

        private fun openApp(context: Context): PendingIntent =
            PendingIntent.getActivity(
                context,
                64,
                Intent(context, MainActivity::class.java)
                    .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )

        private fun update(context: Context, manager: AppWidgetManager, ids: IntArray) {
            val store = TrackingStore(context)
            val views = RemoteViews(context.packageName, R.layout.widget_projects)
            // Freier Tag ohne Buchung: Bild und Gruß statt der Liste mit den
            // Start-Knöpfen; ein Tipp öffnet die App.
            val free = FreeDays.showToday(context, store)
            if (free != null) {
                views.setTextViewText(R.id.widget_projects_status, "")
                views.setViewVisibility(R.id.widget_projects_list, View.GONE)
                views.setViewVisibility(R.id.widget_projects_empty, View.GONE)
                views.setViewVisibility(R.id.widget_projects_free, View.VISIBLE)
                FreeDays.apply(
                    views,
                    free,
                    R.id.widget_projects_free_icon,
                    R.id.widget_projects_free_label,
                    R.id.widget_projects_free_wish,
                )
                val open = openApp(context)
                views.setOnClickPendingIntent(R.id.widget_projects_header, open)
                views.setOnClickPendingIntent(R.id.widget_projects_free, open)
                manager.updateAppWidget(ids, views)
                TrackingWidget.refresh(context)
                return
            }
            // Android wendet Änderungen auf die bestehende Ansicht an (gleiches
            // Layout): den freien Tag wieder ausblenden; Liste bzw. Hinweis
            // ohne Projekte regelt danach die leere Ansicht der Liste.
            views.setViewVisibility(R.id.widget_projects_free, View.GONE)
            views.setViewVisibility(R.id.widget_projects_list, View.VISIBLE)
            views.setTextViewText(R.id.widget_projects_status, store.statusText(Instant.now()))
            views.setTextViewText(
                R.id.widget_projects_empty,
                if (store.projectBooking()) "Keine Projekte"
                else "Projekte sind ausgeschaltet.\nEinschalten in der App: Einstellungen → Projekte",
            )
            for (id in ids) {
                // Je Widget eine eigene Adresse, sonst teilt Android die Liste.
                val service = Intent(context, ProjectsWidgetService::class.java)
                    .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
                service.data = Uri.parse(service.toUri(Intent.URI_INTENT_SCHEME))
                @Suppress("DEPRECATION")
                views.setRemoteAdapter(R.id.widget_projects_list, service)
                views.setEmptyView(R.id.widget_projects_list, R.id.widget_projects_empty)
                // Vorlage für die Knöpfe der Zeilen; das Projekt trägt jede
                // Zeile selbst ein (daher veränderlich).
                views.setPendingIntentTemplate(
                    R.id.widget_projects_list,
                    PendingIntent.getBroadcast(
                        context,
                        63,
                        Intent(context, NotificationActionReceiver::class.java),
                        PendingIntent.FLAG_UPDATE_CURRENT or
                            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0),
                    ),
                )
                val open = openApp(context)
                views.setOnClickPendingIntent(R.id.widget_projects_header, open)
                views.setOnClickPendingIntent(R.id.widget_projects_empty, open)
                manager.updateAppWidget(id, views)
            }
            @Suppress("DEPRECATION")
            manager.notifyAppWidgetViewDataChanged(ids, R.id.widget_projects_list)
            // Stellt den Tick um Mitternacht, falls nur dieses Widget liegt.
            TrackingWidget.refresh(context)
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        update(context.applicationContext, manager, ids)
    }

    override fun onDisabled(context: Context) = TrackingWidget.refresh(context)
}

/** Liefert die Zeilen der Liste von [ProjectsWidget]. */
class ProjectsWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory = Factory(applicationContext)

    private class Factory(private val context: Context) : RemoteViewsFactory {
        private var rows: List<TrackingStore.ProjectRow> = emptyList()

        override fun onCreate() {}

        override fun onDataSetChanged() {
            rows = try {
                TrackingStore(context).projectRows()
            } catch (e: Exception) {
                emptyList()
            }
        }

        override fun onDestroy() {}

        override fun getCount(): Int = rows.size

        override fun getViewAt(position: Int): RemoteViews? {
            val row = rows.getOrNull(position) ?: return null
            if (row.header) {
                return RemoteViews(context.packageName, R.layout.widget_project_header).apply {
                    setTextViewText(R.id.widget_project_group, row.name)
                }
            }
            val views = RemoteViews(context.packageName, R.layout.widget_project_row)
            views.setTextViewText(R.id.widget_project_name, row.name)
            val level = ProjectsWidget.dotLevel(row)
            if (level == null) {
                views.setViewVisibility(R.id.widget_project_dot, View.GONE)
            } else {
                views.setViewVisibility(R.id.widget_project_dot, View.VISIBLE)
                views.setInt(R.id.widget_project_dot, "setImageLevel", level)
            }
            // Am laufenden Projekt pausiert der Knopf, sonst startet er
            // darin bzw. wechselt dorthin. Was angezeigt wird, ist gemeint:
            // „Pause“ startet nichts, falls inzwischen anderswo pausiert wurde.
            views.setImageViewResource(
                R.id.widget_project_button,
                if (row.running) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
            )
            views.setContentDescription(
                R.id.widget_project_button,
                if (row.running) "Pause" else "In ${row.name} starten",
            )
            views.setViewVisibility(R.id.widget_project_running, if (row.running) View.VISIBLE else View.GONE)
            val fill = Intent()
            if (row.running) {
                fill.action = NotificationActionReceiver.ACTION_PAUSE
            } else {
                fill.action = NotificationActionReceiver.ACTION_PROJECT
                fill.putExtra(NotificationActionReceiver.EXTRA_PROJECT, row.id ?: "")
            }
            views.setOnClickFillInIntent(R.id.widget_project_button, fill)
            return views
        }

        override fun getLoadingView(): RemoteViews? = null

        override fun getViewTypeCount(): Int = 2

        override fun getItemId(position: Int): Long = position.toLong()

        override fun hasStableIds(): Boolean = false
    }
}
