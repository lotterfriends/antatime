package com.lotterfriends.antatime

import android.app.backup.BackupAgent
import android.app.backup.BackupDataInput
import android.app.backup.BackupDataOutput
import android.app.backup.FullBackupDataOutput
import android.content.Context
import android.os.Build
import android.os.ParcelFileDescriptor
import java.io.File

/**
 * Gerätesicherung von Android: Ins Google-Konto kommen die Daten der App nur,
 * wenn es in den Einstellungen eingeschaltet ist („Im Google-Konto sichern“,
 * siehe `loadCloudBackup` in lib/repository.dart).
 *
 * Läuft in einem eigenen Start des App-Prozesses, ohne Flutter.
 */
class DataBackupAgent : BackupAgent() {
    override fun onFullBackup(data: FullBackupDataOutput) {
        if (enabled() || isDeviceTransfer(data)) {
            super.onFullBackup(data)
            return
        }
        // Statt gar nichts eine Datei ohne Inhalt sichern: Sie ersetzt eine
        // frühere Sicherung im Google-Konto. Ohne Daten bliebe diese stehen.
        val marker = File(filesDir, MARKER)
        marker.writeText("aus")
        fullBackupFile(marker, data)
    }

    private fun enabled(): Boolean =
        getSharedPreferences(TrackingStore.PREFS_FILE, Context.MODE_PRIVATE)
            .getString(KEY_CLOUD_BACKUP, null) == "on"

    /** Umzug direkt von Gerät zu Gerät, ohne Google-Konto: immer erlaubt. */
    private fun isDeviceTransfer(data: FullBackupDataOutput): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
            data.transportFlags and FLAG_DEVICE_TO_DEVICE_TRANSFER != 0

    // Nur für das ältere Verfahren mit Schlüssel und Wert; hier ungenutzt
    // (android:fullBackupOnly).
    override fun onBackup(
        oldState: ParcelFileDescriptor?,
        data: BackupDataOutput?,
        newState: ParcelFileDescriptor?,
    ) = Unit

    override fun onRestore(
        data: BackupDataInput?,
        appVersionCode: Int,
        newState: ParcelFileDescriptor?,
    ) = Unit

    private companion object {
        const val KEY_CLOUD_BACKUP = "cloudBackup"
        const val MARKER = "cloud-backup-off"
    }
}
