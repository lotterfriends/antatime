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
    }

    override fun onReceive(context: Context, intent: Intent) {
        val store = TrackingStore(context)
        when (intent.action) {
            ACTION_TOGGLE -> store.toggle()
            ACTION_STOP -> store.stop()
            ACTION_START -> store.start()
            else -> return
        }
        if (store.startedToday()) ReminderScheduler.cancelShown(context)
        if (intent.action == ACTION_STOP) {
            TargetReminder.cancelShown(context)
            WeekTargetReminder.cancelShown(context)
        }
        // Nach Start/Pause die Alarme für Tages- und Wochenstunden neu stellen.
        TargetReminder.schedule(context)
        WeekTargetReminder.schedule(context)
        // Pause begonnen → an ihr Ende erinnern; weitergearbeitet → entfällt.
        BreakReminder.schedule(context)
        TrackingNotification.refresh(context)
        // Geöffnete App sofort aktualisieren.
        MainActivity.notifyDataChanged()
    }
}
