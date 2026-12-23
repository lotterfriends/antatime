package com.lotterfriends.antatime

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Verarbeitet Start/Pause und Feierabend aus der Benachrichtigung – auch bei geschlossener App. */
class NotificationActionReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_TOGGLE = "com.lotterfriends.antatime.TOGGLE"
        const val ACTION_STOP = "com.lotterfriends.antatime.STOP"
        const val ACTION_START = "com.lotterfriends.antatime.START"

        /** Nur pausieren, falls die Arbeitszeit (noch) läuft. */
        const val ACTION_PAUSE = "com.lotterfriends.antatime.PAUSE"

        /**
         * Im Projekt [EXTRA_PROJECT] starten bzw. die laufende Arbeitszeit
         * ab jetzt darauf buchen (Projekt-Widget, siehe
         * [TrackingStore.startProject]); ohne das Extra: Standardprojekt.
         */
        const val ACTION_PROJECT = "com.lotterfriends.antatime.PROJECT"
        const val EXTRA_PROJECT = "projectId"

        /**
         * Führt [action] aus und zieht alles nach, was vom Zustand abhängt –
         * auch für den automatischen Start/Stopp am Arbeitsort ([Presence]).
         */
        fun perform(context: Context, action: String?, projectId: String? = null) {
            val store = TrackingStore(context)
            when (action) {
                ACTION_TOGGLE -> store.toggle()
                ACTION_STOP -> store.stop()
                ACTION_START -> store.start()
                ACTION_PAUSE -> if (store.running() != null) store.toggle()
                ACTION_PROJECT -> if (store.projectBooking()) store.startProject(projectId)
                else -> return
            }
            if (store.startedToday()) ReminderScheduler.cancelShown(context)
            if (action == ACTION_STOP) {
                TargetReminder.cancelShown(context)
                WeekTargetReminder.cancelShown(context)
            }
            // Nach Start/Pause die Alarme für Tages- und Wochenstunden neu stellen.
            TargetReminder.schedule(context)
            WeekTargetReminder.schedule(context)
            BudgetReminder.schedule(context)
            // Pause begonnen → an ihr Ende erinnern; weitergearbeitet → entfällt.
            BreakReminder.schedule(context)
            ForgottenReminder.schedule(context)
            Presence.onTrackingChanged(context)
            TrackingNotification.refresh(context)
            // Geöffnete App sofort aktualisieren.
            MainActivity.notifyDataChanged()
            // Ohne laufende App (und ohne gehaltene Verbindung) die Änderung
            // gleich abgleichen – auch wenn keine Benachrichtigung sichtbar
            // ist (Umschalten über Widget oder Kachel), sonst ginge sie erst
            // mit dem nächsten regelmäßigen Abgleich raus.
            if (!AppEngine.isRunning) BackgroundSync.syncSoon(context)
        }
    }

    override fun onReceive(context: Context, intent: Intent) =
        perform(context, intent.action, intent.getStringExtra(EXTRA_PROJECT)?.takeIf { it.isNotEmpty() })
}
