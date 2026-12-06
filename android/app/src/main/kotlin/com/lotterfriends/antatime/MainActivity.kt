package com.lotterfriends.antatime

import android.content.Context
import android.content.pm.PackageManager
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import java.lang.ref.WeakReference

class MainActivity : FlutterActivity() {
    companion object {
        private const val PERMISSION_REQUEST = 7001

        /** Teilt der Flutter-Seite mit, dass die Daten außerhalb geändert wurden. */
        fun notifyDataChanged() = AppEngine.notifyDataChanged()

        private var instance: WeakReference<MainActivity>? = null

        /** Das offene Fenster – für Berechtigungsfragen und das Play-Update. */
        val current: MainActivity? get() = instance?.get()
    }

    /** Wartet auf die Antwort auf [askPermissions]. */
    private var permissionResult: ((Map<String, Boolean>) -> Unit)? = null

    /** Die gemeinsame Engine (siehe [AppEngine]), läuft womöglich schon. */
    override fun provideFlutterEngine(context: Context): FlutterEngine = AppEngine.obtain(context)

    /** Der Sync soll weiterlaufen, wenn das Fenster geschlossen wird. */
    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        instance = WeakReference(this)
    }

    override fun onDestroy() {
        if (current === this) instance = null
        permissionResult?.invoke(emptyMap())
        permissionResult = null
        super.onDestroy()
    }

    /**
     * Fragt nach [permissions]; [done] bekommt je Berechtigung, ob sie
     * erteilt wurde (leer, wenn die Frage nicht gestellt werden konnte).
     */
    fun askPermissions(permissions: Array<String>, done: (Map<String, Boolean>) -> Unit) {
        // Eine noch offene Frage gilt als nicht beantwortet.
        permissionResult?.invoke(emptyMap())
        permissionResult = done
        requestPermissions(permissions, PERMISSION_REQUEST)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != PERMISSION_REQUEST) return
        val done = permissionResult ?: return
        permissionResult = null
        done(
            permissions.indices.associate {
                permissions[it] to (grantResults.getOrNull(it) == PackageManager.PERMISSION_GRANTED)
            }
        )
    }
}
