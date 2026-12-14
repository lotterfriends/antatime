package com.lotterfriends.antatime

import android.content.ComponentName
import android.content.Context
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.util.Log

/**
 * Kachel in den Schnelleinstellungen: Start/Pause mit einem Tipp, aktiv
 * (hervorgehoben), solange die Arbeitszeit läuft.
 *
 * Umgeschaltet wird über [NotificationActionReceiver.perform] wie bei
 * Widget und Benachrichtigung, also auch bei geschlossener App. Auf dem
 * Sperrbildschirm muss das Gerät erst entsperrt werden. Den Stand zeichnet
 * Android beim Aufziehen der Schnelleinstellungen über [onStartListening]
 * neu; ändert er sich, während sie offen sind (z. B. über die
 * Benachrichtigung), stößt [refresh] das an.
 */
class TrackingTile : TileService() {
    companion object {
        private const val TAG = "TrackingTile"

        /** Bittet Android, die Kachel neu zu zeichnen (falls sie abgelegt ist). */
        fun refresh(context: Context) {
            try {
                requestListeningState(context, ComponentName(context, TrackingTile::class.java))
            } catch (e: SecurityException) {
                // Manche Geräte werfen, wenn die Kachel gerade nicht abgelegt ist.
            } catch (e: IllegalArgumentException) {
                Log.w(TAG, "Kachel nicht gefunden", e)
            }
        }
    }

    override fun onStartListening() {
        super.onStartListening()
        update()
    }

    override fun onClick() {
        super.onClick()
        // Nicht jeder, der das gesperrte Gerät in der Hand hat, soll die
        // Arbeitszeit umschalten können.
        if (isLocked) unlockAndRun { toggle() } else toggle()
    }

    private fun toggle() {
        NotificationActionReceiver.perform(this, NotificationActionReceiver.ACTION_TOGGLE)
        update()
    }

    private fun update() {
        val tile = qsTile ?: return
        val store = TrackingStore(this)
        val running = store.running() != null
        val status = store.statusText()
        val label = getString(R.string.tile_label)
        tile.state = if (running) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.icon = Icon.createWithResource(
            this,
            if (running) R.drawable.ic_stat_running else R.drawable.ic_stat_paused,
        )
        tile.contentDescription = if (running) "$label pausieren" else "$label starten"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.label = label
            tile.subtitle = status
        } else {
            // Ohne Untertitel wenigstens zeigen, ob sie läuft.
            tile.label = if (running) "$label läuft" else label
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            tile.stateDescription = status
        }
        tile.updateTile()
    }
}
