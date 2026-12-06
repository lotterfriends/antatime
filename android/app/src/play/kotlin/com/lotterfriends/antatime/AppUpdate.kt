package com.lotterfriends.antatime

import android.content.Context
import android.content.Intent
import android.net.Uri
import com.google.android.play.core.appupdate.AppUpdateInfo
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Play-Variante: Updates kommen aus dem Play Store. Die App lädt und
 * installiert nichts selbst (siehe src/github für die APK-Variante), fragt
 * aber den Store, ob es eine neuere Version gibt, und führt auf Wunsch
 * dorthin (lib/update/store_update.dart).
 */
object AppUpdate {
    private const val CHANNEL = "antatime/update"

    fun register(app: Context, engine: FlutterEngine) {
        val manager = AppUpdateManagerFactory.create(app)
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                // Gibt es im Play Store eine neuere Version?
                "storeCheck" -> manager.appUpdateInfo
                    .addOnSuccessListener { info -> result.success(available(info)) }
                    .addOnFailureListener { e ->
                        // Z. B. nicht aus dem Play Store installiert.
                        result.error("check", e.message, null)
                    }
                // Update des Play Stores starten; gelingt das nicht, den
                // Eintrag der App im Store öffnen.
                "storeUpdate" -> manager.appUpdateInfo
                    .addOnSuccessListener { info ->
                        val activity = MainActivity.current
                        val started = activity != null && available(info) &&
                            info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE) &&
                            try {
                                manager.startUpdateFlow(
                                    info,
                                    activity,
                                    AppUpdateOptions.defaultOptions(AppUpdateType.IMMEDIATE),
                                )
                                true
                            } catch (e: Exception) {
                                false
                            }
                        if (!started) openStore(app)
                        result.success(null)
                    }
                    .addOnFailureListener {
                        openStore(app)
                        result.success(null)
                    }
                else -> result.notImplemented()
            }
        }
    }

    private fun available(info: AppUpdateInfo): Boolean =
        info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE ||
            // Ein begonnenes Update lässt sich so fortsetzen.
            info.updateAvailability() == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS

    private fun openStore(app: Context) {
        val context = MainActivity.current ?: app
        fun view(uri: String) = Intent(Intent.ACTION_VIEW, Uri.parse(uri))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            context.startActivity(
                view("market://details?id=${app.packageName}").setPackage("com.android.vending")
            )
        } catch (e: Exception) {
            try {
                context.startActivity(
                    view("https://play.google.com/store/apps/details?id=${app.packageName}")
                )
            } catch (e: Exception) {
                // Weder Play Store noch Browser.
            }
        }
    }
}
