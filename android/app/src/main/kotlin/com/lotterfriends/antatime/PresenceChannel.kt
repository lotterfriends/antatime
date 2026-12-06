package com.lotterfriends.antatime

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.location.Address
import android.location.Geocoder
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.location.LocationManagerCompat
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * Verbindung der Einstellungen „Arbeitsort“ und „Arbeits-WLAN“
 * (lib/presence.dart) zur nativen Seite ([Presence]): Berechtigungen
 * abfragen, den aktuellen Standort bzw. das aktuelle WLAN übernehmen und die
 * Einstellungen anwenden.
 *
 * Nach Berechtigungen wird nur von hier gefragt – also erst, wenn die
 * Flutter-Seite sie nach ihrer Erklärung anfordert.
 */
object PresenceChannel {
    private const val CHANNEL = "antatime/presence"

    fun register(app: Context, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(status(app))
                "requestForeground" -> request(
                    arrayOf(
                        Manifest.permission.ACCESS_FINE_LOCATION,
                        Manifest.permission.ACCESS_COARSE_LOCATION,
                    ),
                    result,
                ) { Presence.hasFineLocation(app) }
                "requestBackground" ->
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                        result.success(true)
                    } else {
                        // Ab Android 11 öffnet das die Seite in den Einstellungen.
                        request(arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION), result) {
                            Presence.hasBackgroundLocation(app)
                        }
                    }
                "openAppSettings" -> {
                    open(
                        app,
                        Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", app.packageName, null),
                        ),
                    )
                    result.success(null)
                }
                "openLocationSettings" -> {
                    open(app, Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                    result.success(null)
                }
                "currentLocation" -> currentLocation(app, result)
                "currentWifi" -> result.success(Presence.currentSsid(app))
                "geocode" -> geocode(app, call.arguments as? String, result)
                "apply" -> Presence.apply(app, call.arguments as? String) { error ->
                    result.success(error)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun status(app: Context): Map<String, Any> {
        val location = app.getSystemService(LocationManager::class.java)
        return mapOf(
            "fine" to Presence.hasFineLocation(app),
            "background" to Presence.hasBackgroundLocation(app),
            "locationEnabled" to (location != null && LocationManagerCompat.isLocationEnabled(location)),
            "playServices" to Presence.hasPlayServices(app),
            "notifications" to NotificationManagerCompat.from(app).areNotificationsEnabled(),
            // Ab Android 11 wird der Zugriff im Hintergrund in den Einstellungen erteilt.
            "backgroundInSettings" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R),
        )
    }

    private fun request(
        permissions: Array<String>,
        result: MethodChannel.Result,
        granted: () -> Boolean,
    ) {
        if (granted()) {
            result.success(true)
            return
        }
        val activity = MainActivity.current
        if (activity == null) {
            result.success(false)
            return
        }
        activity.askPermissions(permissions) { result.success(granted()) }
    }

    private fun open(app: Context, intent: Intent) {
        try {
            (MainActivity.current ?: app).startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
            // Seite gibt es auf diesem Gerät nicht.
        }
    }

    /**
     * Sucht die Koordinaten zu einer Adresse, um sie als Arbeitsort zu
     * übernehmen. Dafür fragt Android den Ortsdienst des Geräts (in der Regel
     * Google) – die eingegebene Adresse wird also dorthin gesendet. Eine
     * Berechtigung ist dafür nicht nötig.
     */
    private fun geocode(app: Context, query: String?, result: MethodChannel.Result) {
        if (query.isNullOrBlank()) {
            result.success(emptyList<Any>())
            return
        }
        if (!Geocoder.isPresent()) {
            result.error(
                "unavailable", "Auf diesem Gerät lassen sich keine Adressen nachschlagen", null
            )
            return
        }
        val main = Handler(Looper.getMainLooper())
        // Die Abfrage geht ins Netz und blockiert.
        Thread {
            try {
                @Suppress("DEPRECATION")
                val found = Geocoder(app, Locale.getDefault()).getFromLocationName(query, 5)
                    ?: emptyList()
                val places = found
                    .filter { it.hasLatitude() && it.hasLongitude() }
                    .map {
                        mapOf(
                            "latitude" to it.latitude,
                            "longitude" to it.longitude,
                            "label" to label(it, query),
                        )
                    }
                main.post { result.success(places) }
            } catch (e: Exception) {
                main.post {
                    result.error(
                        "unavailable",
                        "Die Adresse ließ sich nicht nachschlagen – besteht eine Internetverbindung?",
                        null,
                    )
                }
            }
        }.start()
    }

    private fun label(address: Address, query: String): String =
        (0..address.maxAddressLineIndex)
            .mapNotNull { address.getAddressLine(it) }
            .joinToString(", ")
            .ifEmpty { address.featureName ?: query.trim() }

    /** Einmalig den Standort bestimmen, um ihn als Arbeitsort zu übernehmen. */
    @SuppressLint("MissingPermission")
    private fun currentLocation(app: Context, result: MethodChannel.Result) {
        if (!Presence.hasFineLocation(app)) {
            result.error("permission", "Die Standortberechtigung fehlt", null)
            return
        }
        if (!Presence.hasPlayServices(app)) {
            result.error("unavailable", "Die Google-Play-Dienste fehlen auf diesem Gerät", null)
            return
        }
        try {
            LocationServices.getFusedLocationProviderClient(app)
                .getCurrentLocation(Priority.PRIORITY_HIGH_ACCURACY, CancellationTokenSource().token)
                .addOnSuccessListener { location ->
                    if (location == null) {
                        result.error(
                            "unavailable",
                            "Der Standort ließ sich nicht bestimmen – ist er eingeschaltet?",
                            null,
                        )
                    } else {
                        result.success(
                            mapOf(
                                "latitude" to location.latitude,
                                "longitude" to location.longitude,
                                "accuracy" to location.accuracy.toDouble(),
                            )
                        )
                    }
                }
                .addOnFailureListener {
                    result.error("unavailable", "Der Standort ließ sich nicht bestimmen", null)
                }
        } catch (e: SecurityException) {
            result.error("permission", "Die Standortberechtigung fehlt", null)
        }
    }
}
