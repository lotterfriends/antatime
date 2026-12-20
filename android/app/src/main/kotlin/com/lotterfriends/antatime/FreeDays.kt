package com.lotterfriends.antatime

import android.content.Context
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.time.LocalDate
import java.time.ZoneId

/**
 * Freie Tage für die Widgets (Wochenende, Feiertag, Urlaub, krank …),
 * berechnet von der App (`freeDaysAhead` in lib/free_day.dart) und hier
 * gespeichert, damit die Widgets auch bei geschlossener App und um
 * Mitternacht wissen, ob heute frei ist.
 *
 * An einem freien Tag zeigen die Widgets statt Arbeitszeit und
 * Start-Knopf ein Bild, was für ein Tag es ist, und einen Gruß – aber nur,
 * solange heute nichts erfasst ist und keine Arbeitszeit läuft
 * (heute begonnen, läuft oder bis heute gelaufen). Sonst ganz normal.
 */
object FreeDays {
    private const val PREFS_FILE = "antatime_free_days"
    private const val KEY_DAYS = "days"

    data class Day(val kind: String, val label: String, val wish: String) {
        /** Bild zur Art des Tags (`ic_widget_free_<kind>`). */
        val icon: Int
            get() = when (kind) {
                "holiday" -> R.drawable.ic_widget_free_holiday
                "vacation" -> R.drawable.ic_widget_free_vacation
                "sick" -> R.drawable.ic_widget_free_sick
                "overtime" -> R.drawable.ic_widget_free_overtime
                "other" -> R.drawable.ic_widget_free_other
                else -> R.drawable.ic_widget_free_weekend
            }
    }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_FILE, Context.MODE_PRIVATE)

    /** Speichert die freien Tage als JSON `{"yyyy-MM-dd": {kind, label, wish}}`. */
    fun set(context: Context, json: String?) {
        prefs(context).edit().putString(KEY_DAYS, json).apply()
    }

    /** Ist [day] laut App frei? `null` = Arbeitstag oder unbekannt. */
    fun on(context: Context, day: LocalDate): Day? {
        val json = prefs(context).getString(KEY_DAYS, null) ?: return null
        return try {
            val o = JSONObject(json).optJSONObject(day.toString()) ?: return null
            Day(
                o.optString("kind", "weekend"),
                o.optString("label", "Freier Tag"),
                o.optString("wish", ""),
            )
        } catch (e: Exception) {
            null
        }
    }

    /**
     * Heute frei und noch nichts erfasst? Dann zeigen die Widgets den
     * freien Tag statt Zeit und Knopf.
     */
    fun showToday(context: Context, store: TrackingStore): Day? {
        val free = on(context, LocalDate.now(ZoneId.systemDefault())) ?: return null
        // Gebucht ist, was heute begonnen hat, noch läuft oder über
        // Mitternacht bis heute ging.
        return if (store.startedToday() || store.lastEndToday() != null) null else free
    }

    /**
     * Trägt [day] in die Ansicht `widget_free_*` (Bild, Name, Gruß) ein,
     * die jedes Widget-Layout mitbringt; [wish] `0` = ohne Gruß.
     */
    fun apply(views: RemoteViews, day: Day, icon: Int, label: Int, wish: Int = 0) {
        views.setImageViewResource(icon, day.icon)
        views.setContentDescription(icon, day.label)
        views.setTextViewText(label, day.label)
        if (wish != 0) {
            views.setTextViewText(wish, day.wish)
            views.setViewVisibility(wish, if (day.wish.isEmpty()) View.GONE else View.VISIBLE)
        }
    }
}
