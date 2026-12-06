package com.lotterfriends.antatime

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofenceStatusCodes
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import org.json.JSONObject

/**
 * Arbeitsort und Arbeits-WLAN: Beim Betreten/Verlassen einer Zone um den
 * Arbeitsort bzw. beim Verbinden/Trennen eines bestimmten WLANs wird die
 * Zeiterfassung gestartet/beendet oder per Benachrichtigung danach gefragt.
 *
 * Alles ist optional und gilt nur für dieses Gerät. Die Flutter-Seite
 * (lib/presence.dart) übergibt die Einstellungen als JSON; hier liegen sie
 * in einer eigenen Datei, damit sie auch bei geschlossener App gelesen
 * werden können.
 *
 * - **Arbeitsort:** Geofence der Google-Play-Dienste. Android meldet nur das
 *   Betreten und Verlassen ([PresenceReceiver]); Positionen werden hier
 *   weder abgefragt noch gespeichert.
 * - **Arbeits-WLAN:** Android weckt die App, sobald ein WLAN verbunden ist
 *   (`registerNetworkCallback` mit PendingIntent). Dieser Weckruf gilt nur
 *   einmal und kommt sofort, wenn schon ein WLAN verbunden ist – er wird
 *   deshalb neu gestellt, sobald kein WLAN mehr verbunden ist ([armWake]).
 *   Das Trennen meldet Android einer beendeten App nicht: Solange
 *   irgendein WLAN verbunden ist, wird deshalb alle paar Minuten
 *   nachgesehen ([POLL_RUNNING_MS], [POLL_IDLE_MS]); läuft der Prozess,
 *   kommt das Trennen sofort an ([watch]).
 */
object Presence {
    private const val PREFS_FILE = "antatime_presence"
    private const val KEY_CONFIG = "config"

    /** Zuletzt erkannter Zustand: mit dem Arbeits-WLAN verbunden. */
    private const val KEY_WIFI_INSIDE = "wifiInside"

    /** Angezeigte Frage: `start`, `stop` oder fehlt (keine bzw. nur ein Hinweis). */
    private const val KEY_SHOWN = "shown"

    /** Zeitpunkt (ms), zu dem die Zone nach einem Neustart des Geräts eingerichtet wurde. */
    private const val KEY_BOOT_AT = "bootAt"

    /** So lange gilt ein Betreten als „beim Einschalten schon am Arbeitsort“. */
    private const val BOOT_WINDOW_MS = 5 * 60_000L

    private const val CHANNEL_ID = "presence"
    const val NOTIFICATION_ID = 6
    const val ACTION_GEOFENCE = "com.lotterfriends.antatime.PRESENCE_GEOFENCE"
    const val ACTION_WIFI = "com.lotterfriends.antatime.PRESENCE_WIFI"
    const val ACTION_WIFI_POLL = "com.lotterfriends.antatime.PRESENCE_WIFI_POLL"

    private const val GEOFENCE_ID = "work"
    private const val UNKNOWN_SSID = "<unknown ssid>"

    /** Nachsehen, ob das Arbeits-WLAN noch verbunden ist: bei laufender Zeit … */
    private const val POLL_RUNNING_MS = 5 * 60_000L

    /**
     * … und sonst, solange irgendein WLAN verbunden ist: damit der gemerkte
     * Zustand nicht veraltet und der Weckruf nach dem Trennen neu gestellt
     * wird.
     */
    private const val POLL_IDLE_MS = 15 * 60_000L

    private const val OFF = "off"
    private const val NOTIFY = "notify"
    private const val AUTO = "auto"

    private val main = Handler(Looper.getMainLooper())

    enum class Source { PLACE, WIFI }

    /** Einstellungen wie `PresenceConfig.toJson` in Dart. */
    class Config(json: JSONObject) {
        val latitude: Double? = json.optDouble("latitude").takeIf { !it.isNaN() }
        val longitude: Double? = json.optDouble("longitude").takeIf { !it.isNaN() }
        val radius: Float = json.optDouble("radius", 150.0).toFloat()
        val placeEnter: String = json.optString("placeEnter", OFF)
        val placeLeave: String = json.optString("placeLeave", OFF)
        val ssid: String? = json.optString("ssid").takeIf { it.isNotEmpty() }
        val wifiEnter: String = json.optString("wifiEnter", OFF)
        val wifiLeave: String = json.optString("wifiLeave", OFF)

        val placeActive: Boolean
            get() = latitude != null && longitude != null &&
                (placeEnter != OFF || placeLeave != OFF)
        val wifiActive: Boolean
            get() = ssid != null && (wifiEnter != OFF || wifiLeave != OFF)
    }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_FILE, Context.MODE_PRIVATE)

    private fun config(context: Context): Config? =
        try {
            prefs(context).getString(KEY_CONFIG, null)?.let { Config(JSONObject(it)) }
        } catch (e: Exception) {
            null
        }

    fun hasFineLocation(context: Context): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    fun hasBackgroundLocation(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            ContextCompat.checkSelfPermission(
                context, Manifest.permission.ACCESS_BACKGROUND_LOCATION
            ) == PackageManager.PERMISSION_GRANTED

    fun hasPlayServices(context: Context): Boolean =
        GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) ==
            ConnectionResult.SUCCESS

    /**
     * Neue Einstellungen von der Flutter-Seite ([json] = `null`: nichts
     * eingerichtet). [done] bekommt eine Fehlermeldung, falls die Zone nicht
     * eingerichtet werden konnte, sonst `null`.
     *
     * Die App meldet ihre Einstellungen auch bei jedem Start – dann wird
     * alles nur aufgefrischt. Nach einer Änderung gilt der Ort, an dem man
     * gerade ist, als Ausgangslage: Wer die Funktion am Arbeitsplatz
     * einschaltet, löst damit nicht sofort einen Start aus.
     */
    fun apply(context: Context, json: String?, done: (String?) -> Unit) {
        val app = context.applicationContext
        val p = prefs(app)
        val changed = p.getString(KEY_CONFIG, null) != json
        if (changed) {
            p.edit().apply {
                if (json == null) remove(KEY_CONFIG) else putString(KEY_CONFIG, json)
            }.commit()
            cancelShown(app)
        }
        val cfg = config(app)
        registerWifi(app, cfg)
        if (cfg?.wifiActive == true) {
            if (changed) {
                p.edit().putBoolean(KEY_WIFI_INSIDE, wifiState(app, cfg) == true).commit()
                armPoll(app)
            } else {
                checkWifi(app)
            }
        }
        registerGeofence(app, cfg, initialEnter = false, done)
    }

    /**
     * Nach Neustart oder Update der App: Android vergisst dabei Zonen,
     * Netzwerk-Beobachter und Alarme. Wurde das Gerät am Arbeitsort
     * eingeschaltet ([boot]), zählt das als Betreten.
     */
    fun restore(context: Context, boot: Boolean) {
        val app = context.applicationContext
        val cfg = config(app) ?: return
        if (boot) prefs(app).edit().putLong(KEY_BOOT_AT, System.currentTimeMillis()).commit()
        registerWifi(app, cfg)
        if (cfg.wifiActive) checkWifi(app)
        registerGeofence(app, cfg, initialEnter = boot) {}
    }

    // ---------------------------------------------------------------- Arbeitsort

    private fun geofenceIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            60,
            Intent(context, PresenceReceiver::class.java).setAction(ACTION_GEOFENCE),
            // Die Play-Dienste tragen das Ereignis in den Intent ein.
            PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0),
        )

    @SuppressLint("MissingPermission")
    private fun registerGeofence(
        app: Context,
        cfg: Config?,
        initialEnter: Boolean,
        done: (String?) -> Unit,
    ) {
        if (!hasPlayServices(app)) {
            done(
                if (cfg?.placeActive == true) {
                    "Der Arbeitsort braucht die Google-Play-Dienste, die auf diesem Gerät fehlen"
                } else {
                    null
                }
            )
            return
        }
        val client = LocationServices.getGeofencingClient(app)
        val pending = geofenceIntent(app)
        if (cfg == null || !cfg.placeActive) {
            client.removeGeofences(pending)
            done(null)
            return
        }
        if (!hasFineLocation(app) || !hasBackgroundLocation(app)) {
            client.removeGeofences(pending)
            done("Die Standortberechtigung fehlt")
            return
        }
        val fence = Geofence.Builder()
            .setRequestId(GEOFENCE_ID)
            .setCircularRegion(cfg.latitude!!, cfg.longitude!!, cfg.radius)
            .setExpirationDuration(Geofence.NEVER_EXPIRE)
            .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_ENTER or Geofence.GEOFENCE_TRANSITION_EXIT)
            .build()
        val request = GeofencingRequest.Builder()
            .setInitialTrigger(if (initialEnter) GeofencingRequest.INITIAL_TRIGGER_ENTER else 0)
            .addGeofence(fence)
            .build()
        try {
            // Dieselbe ID ersetzt eine schon eingerichtete Zone.
            client.addGeofences(request, pending)
                .addOnSuccessListener { done(null) }
                .addOnFailureListener { e -> done(geofenceError(e)) }
        } catch (e: SecurityException) {
            done("Die Standortberechtigung fehlt")
        }
    }

    private fun geofenceError(e: Exception): String =
        when ((e as? ApiException)?.statusCode) {
            GeofenceStatusCodes.GEOFENCE_NOT_AVAILABLE ->
                "Der Standort ist ausgeschaltet – bitte in den Android-Einstellungen einschalten"
            GeofenceStatusCodes.GEOFENCE_INSUFFICIENT_LOCATION_PERMISSION ->
                "Die Standortberechtigung fehlt"
            else -> "Die Zone um den Arbeitsort ließ sich nicht einrichten"
        }

    /** Android meldet das Betreten oder Verlassen der Zone. */
    fun onGeofence(context: Context, intent: Intent) {
        val event = GeofencingEvent.fromIntent(intent) ?: return
        if (event.hasError()) return
        when (event.geofenceTransition) {
            Geofence.GEOFENCE_TRANSITION_ENTER -> handle(context, Source.PLACE, enter = true)
            Geofence.GEOFENCE_TRANSITION_EXIT -> handle(context, Source.PLACE, enter = false)
        }
    }

    // --------------------------------------------------------------- Arbeits-WLAN

    private fun wifiRequest(): NetworkRequest =
        NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI).build()

    private fun wifiIntent(context: Context, action: String, code: Int): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            code,
            Intent(context, PresenceReceiver::class.java).setAction(action),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    /** Beobachter dieses Prozesses (meldet auch das Trennen, solange er läuft). */
    private var callback: ConnectivityManager.NetworkCallback? = null

    /** Lässt Android die App wecken, sobald ein WLAN verbunden ist – oder nicht mehr. */
    private fun registerWifi(app: Context, cfg: Config?) {
        val cm = app.getSystemService(ConnectivityManager::class.java) ?: return
        val active = cfg?.wifiActive == true
        armWake(app, cm, active)
        if (!active) {
            app.getSystemService(AlarmManager::class.java)
                ?.cancel(wifiIntent(app, ACTION_WIFI_POLL, 62))
            prefs(app).edit().remove(KEY_WIFI_INSIDE).apply()
        }
        watch(app, cm, active)
    }

    /**
     * Stellt den Weckruf für das nächste verbundene WLAN (neu) oder nimmt
     * ihn zurück. Android liefert ihn nur einmal aus – und sofort, wenn
     * schon ein WLAN verbunden ist.
     */
    private fun armWake(app: Context, cm: ConnectivityManager, active: Boolean) {
        val pending = wifiIntent(app, ACTION_WIFI, 61)
        try {
            cm.unregisterNetworkCallback(pending)
        } catch (e: Exception) {
            // War nicht angemeldet.
        }
        if (!active) return
        try {
            cm.registerNetworkCallback(wifiRequest(), pending)
        } catch (e: Exception) {
            // Zu viele Beobachter o. Ä. – dann bleibt das Nachsehen per Alarm.
        }
    }

    @Synchronized
    private fun watch(app: Context, cm: ConnectivityManager, active: Boolean) {
        val current = callback
        if (active && current == null) {
            val created = object : ConnectivityManager.NetworkCallback() {
                // Kurz warten: Der Name des WLANs steht nicht sofort fest.
                override fun onAvailable(network: Network) = checkSoon(app)
                override fun onLost(network: Network) = checkSoon(app)
            }
            try {
                cm.registerNetworkCallback(wifiRequest(), created)
                callback = created
            } catch (e: Exception) {
                // Siehe registerWifi.
            }
        } else if (!active && current != null) {
            try {
                cm.unregisterNetworkCallback(current)
            } catch (e: Exception) {
                // War nicht mehr angemeldet.
            }
            callback = null
        }
    }

    private fun checkSoon(app: Context, done: (() -> Unit)? = null) {
        main.postDelayed({
            try {
                checkWifi(app)
            } finally {
                done?.invoke()
            }
        }, 2_000)
    }

    /** Ein WLAN wurde verbunden (von Android geweckt): gleich nachsehen. */
    fun onWifiAvailable(context: Context, done: () -> Unit) =
        checkSoon(context.applicationContext, done)

    /** Name des verbundenen WLANs – `null`, wenn Android ihn nicht verrät. */
    @Suppress("DEPRECATION")
    fun currentSsid(context: Context): String? {
        val wifi = context.applicationContext.getSystemService(WifiManager::class.java)
            ?: return null
        val raw = try {
            wifi.connectionInfo?.ssid
        } catch (e: Exception) {
            null
        }
        if (raw.isNullOrEmpty() || raw == UNKNOWN_SSID) return null
        // Namen stehen in Anführungszeichen (sonst ist es eine Hex-Folge).
        return if (raw.length >= 2 && raw.startsWith("\"") && raw.endsWith("\"")) {
            raw.substring(1, raw.length - 1)
        } else {
            raw
        }
    }

    @Suppress("DEPRECATION")
    private fun wifiConnected(context: Context): Boolean {
        val cm = context.getSystemService(ConnectivityManager::class.java) ?: return false
        return cm.allNetworks.any {
            cm.getNetworkCapabilities(it)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
        }
    }

    /**
     * Mit dem Arbeits-WLAN verbunden? `null`, wenn ein WLAN verbunden ist,
     * Android dessen Namen aber nicht nennt (Berechtigung entzogen oder
     * Standort ausgeschaltet).
     */
    private fun wifiState(context: Context, cfg: Config): Boolean? {
        if (!wifiConnected(context)) return false
        val ssid = currentSsid(context) ?: return null
        return ssid == cfg.ssid
    }

    /** Vergleicht den Zustand mit dem zuletzt gemerkten und reagiert auf den Wechsel. */
    @Synchronized
    fun checkWifi(context: Context) {
        val app = context.applicationContext
        val cfg = config(app)
        if (cfg == null || !cfg.wifiActive) return
        val now = wifiState(app, cfg)
        // Kein WLAN mehr: Der Weckruf ist verbraucht – für das nächste neu stellen.
        if (now == false && !wifiConnected(app)) {
            app.getSystemService(ConnectivityManager::class.java)?.let { armWake(app, it, true) }
        }
        val p = prefs(app)
        if (now != null && now != p.getBoolean(KEY_WIFI_INSIDE, false)) {
            p.edit().putBoolean(KEY_WIFI_INSIDE, now).commit()
            handle(app, Source.WIFI, enter = now)
        }
        armPoll(app)
    }

    /**
     * Solange ein WLAN verbunden ist, regelmäßig nachsehen – nur so fällt
     * das Trennen bei beendeter App auf (und nur dann lässt sich der
     * Weckruf für das nächste WLAN neu stellen, siehe [armWake]).
     */
    private fun armPoll(app: Context) {
        val alarm = app.getSystemService(AlarmManager::class.java) ?: return
        val pending = wifiIntent(app, ACTION_WIFI_POLL, 62)
        alarm.cancel(pending)
        val cfg = config(app)
        if (cfg == null || !cfg.wifiActive) return
        val inside = prefs(app).getBoolean(KEY_WIFI_INSIDE, false)
        if (!inside && !wifiConnected(app)) return
        val urgent = inside && cfg.wifiLeave != OFF && TrackingStore(app).running() != null
        alarm.setAndAllowWhileIdle(
            AlarmManager.ELAPSED_REALTIME_WAKEUP,
            SystemClock.elapsedRealtime() + (if (urgent) POLL_RUNNING_MS else POLL_IDLE_MS),
            pending,
        )
    }

    // ------------------------------------------------------------------ Reaktion

    private fun handle(context: Context, source: Source, enter: Boolean) {
        val cfg = config(context) ?: return
        var mode = when (source) {
            Source.PLACE -> if (enter) cfg.placeEnter else cfg.placeLeave
            Source.WIFI -> if (enter) cfg.wifiEnter else cfg.wifiLeave
        }
        if (source == Source.PLACE) {
            // Gerät am Arbeitsort neu gestartet, nachdem heute schon Feierabend
            // war: nicht von selbst wieder starten, nur fragen.
            val p = prefs(context)
            val bootAt = p.getLong(KEY_BOOT_AT, 0)
            if (bootAt != 0L) p.edit().remove(KEY_BOOT_AT).apply()
            val atBoot = kotlin.math.abs(System.currentTimeMillis() - bootAt) < BOOT_WINDOW_MS
            if (enter && atBoot && mode == AUTO && TrackingStore(context).stoppedToday()) {
                mode = NOTIFY
            }
        }
        // Eine Frage der Gegenrichtung ist jetzt überholt.
        cancelShown(context)
        val running = TrackingStore(context).running() != null
        // Läuft schon bzw. läuft gar nicht: nichts zu tun.
        if (enter == running) return
        val where = when (source) {
            Source.PLACE -> if (enter) "Arbeitsort erreicht" else "Arbeitsort verlassen"
            Source.WIFI -> if (enter) "Mit dem Arbeits-WLAN verbunden" else "Arbeits-WLAN getrennt"
        }
        when (mode) {
            AUTO -> {
                NotificationActionReceiver.perform(
                    context,
                    if (enter) NotificationActionReceiver.ACTION_START
                    else NotificationActionReceiver.ACTION_STOP,
                )
                show(
                    context,
                    title = if (enter) "Zeiterfassung gestartet" else "Zeiterfassung beendet",
                    text = where,
                    ask = null,
                    running = enter,
                )
            }
            NOTIFY -> show(
                context,
                title = where,
                text = if (enter) "Zeiterfassung starten?" else "Die Arbeitszeit läuft noch – Feierabend?",
                ask = if (enter) "start" else "stop",
                running = !enter,
            )
        }
    }

    /**
     * Start/Pause/Feierabend – egal von wo: eine überholte Frage entfernen
     * und das Nachsehen nach dem WLAN an den neuen Zustand anpassen.
     */
    fun onTrackingChanged(context: Context) {
        val app = context.applicationContext
        val shown = prefs(app).getString(KEY_SHOWN, null)
        if (shown != null) {
            val running = TrackingStore(app).running() != null
            if ((shown == "start") == running) cancelShown(app)
        }
        if (config(app)?.wifiActive == true) armPoll(app)
    }

    fun cancelShown(context: Context) {
        val p = prefs(context)
        if (p.contains(KEY_SHOWN)) {
            p.edit().remove(KEY_SHOWN).apply()
            NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
        }
    }

    /**
     * [ask]: `start`/`stop` = Frage mit Schaltflächen, `null` = nur Hinweis;
     * [running]: Läuft die Arbeitszeit (für das Symbol)?
     */
    private fun show(context: Context, title: String, text: String, ask: String?, running: Boolean) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        ensureChannel(context)
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val openApp = PendingIntent.getActivity(
            context,
            63,
            Intent(context, MainActivity::class.java)
                .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            flags,
        )
        fun action(code: Int, name: String) = PendingIntent.getBroadcast(
            context,
            code,
            Intent(context, NotificationActionReceiver::class.java).setAction(name),
            flags,
        )
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(if (running) R.drawable.ic_stat_running else R.drawable.ic_stat_paused)
            .setColor(ContextCompat.getColor(context, R.color.notification_accent))
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(openApp)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
        when (ask) {
            "start" -> builder.addAction(
                R.drawable.ic_action_play, "Starten",
                action(64, NotificationActionReceiver.ACTION_START),
            )
            "stop" -> builder
                .addAction(
                    R.drawable.ic_action_stop, "Feierabend",
                    action(65, NotificationActionReceiver.ACTION_STOP),
                )
                .addAction(
                    R.drawable.ic_action_pause, "Pause",
                    action(66, NotificationActionReceiver.ACTION_PAUSE),
                )
        }
        try {
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, builder.build())
            // Hinweise bleiben stehen; nur Fragen werden bei Bedarf entfernt.
            prefs(context).edit().apply {
                if (ask == null) remove(KEY_SHOWN) else putString(KEY_SHOWN, ask)
            }.apply()
        } catch (e: SecurityException) {
            // Berechtigung fehlt – nichts anzeigen.
        }
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID, "Arbeitsort und Arbeits-WLAN", NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Fragen und Hinweise beim Erreichen und Verlassen der Arbeit"
            },
        )
    }
}

/** Ereignisse zu Arbeitsort und Arbeits-WLAN – auch bei geschlossener App. */
class PresenceReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Presence.ACTION_GEOFENCE -> Presence.onGeofence(context, intent)
            Presence.ACTION_WIFI_POLL -> Presence.checkWifi(context)
            Presence.ACTION_WIFI -> {
                // Der Name des WLANs steht erst kurz nach dem Verbinden fest.
                val pending = goAsync()
                Presence.onWifiAvailable(context) { pending.finish() }
            }
        }
    }
}
