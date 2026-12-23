package com.lotterfriends.antatime

import android.Manifest
import android.accounts.Account
import android.accounts.AccountManager
import android.content.ContentProviderOperation
import android.content.ContentResolver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.CalendarContract
import android.provider.CalendarContract.Calendars
import android.provider.CalendarContract.Events
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.time.LocalDate
import java.time.ZoneOffset
import java.util.concurrent.Executors

/**
 * Kalender „Abwesenheiten“ auf dem Gerät (optional, lib/absence_calendar.dart),
 * den Kalender-Apps wie Google Kalender mit anzeigen. Er liegt nur auf diesem
 * Gerät und lässt sich dort nicht bearbeiten: Was in ihm steht, bestimmt
 * allein AnTaTime.
 *
 * Er gehört zu einem eigenen Konto „AnTaTime“ in den Android-Einstellungen
 * ([CalendarAccountService]), nicht zum Konto des Geräts
 * (`ACCOUNT_TYPE_LOCAL`): Android löscht ihn dadurch mit der App, und Google
 * Kalender führt ihn unter „Konten verwalten“ auf.
 */
object AbsenceCalendar {
    private const val CHANNEL = "antatime/calendar"
    private const val TAG = "AbsenceCalendar"
    private const val ACCOUNT_NAME = "AnTaTime"
    private const val CALENDAR_NAME = "Abwesenheiten"
    private const val COLOR = 0xFF00796B.toInt()

    /** Änderungen je Übertragung; zu viele auf einmal lehnt Android ab. */
    private const val BATCH = 100

    private val permissions =
        arrayOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR)

    /** Nacheinander, damit immer der zuletzt gemeldete Stand gilt. */
    private val worker = Executors.newSingleThreadExecutor()

    /** Ganztägiger Termin; [start] und [end] in ms (UTC), [end] zählt nicht mit. */
    data class Event(
        val id: String,
        val title: String,
        val start: Long,
        val end: Long,
        val note: String?,
        val busy: Boolean,
    )

    /** Was zu tun ist, damit im Kalender das Gewünschte steht. */
    data class Changes(
        val delete: List<Long>,
        val update: Map<Long, Event>,
        val insert: List<Event>,
    )

    fun register(app: Context, engine: FlutterEngine) {
        val main = Handler(Looper.getMainLooper())
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermission" -> {
                    val activity = MainActivity.current
                    if (hasPermission(app) || activity == null) {
                        result.success(hasPermission(app))
                    } else {
                        activity.askPermissions(permissions) { result.success(hasPermission(app)) }
                    }
                }
                "apply" -> {
                    val events = (call.arguments as? List<*>)?.mapNotNull { parse(it as? Map<*, *>) }
                    worker.execute {
                        val error = try {
                            if (events == null) remove(app) else write(app, events)
                            null
                        } catch (e: SecurityException) {
                            "Der Zugriff auf den Kalender fehlt"
                        } catch (e: Exception) {
                            Log.w(TAG, "Kalender aktualisieren", e)
                            "Der Kalender ließ sich nicht aktualisieren"
                        }
                        main.post {
                            if (error == null) result.success(null)
                            else result.error("calendar", error, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun hasPermission(app: Context) =
        permissions.all { app.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    fun parse(map: Map<*, *>?): Event? {
        return Event(
            id = map?.get("id") as? String ?: return null,
            title = map["title"] as? String ?: return null,
            start = utc(map["start"] as? String ?: return null),
            end = utc(map["end"] as? String ?: return null),
            note = map["note"] as? String,
            busy = map["busy"] != false,
        )
    }

    /** Ganztägige Termine beginnen in Android um Mitternacht UTC. */
    private fun utc(day: String): Long =
        LocalDate.parse(day).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()

    /** Vergleicht die vorhandenen Termine (Zeile → Inhalt) mit [wanted]. */
    fun changes(existing: List<Pair<Long, Event?>>, wanted: List<Event>): Changes {
        val open = wanted.associateByTo(LinkedHashMap()) { it.id }
        val delete = mutableListOf<Long>()
        val update = mutableMapOf<Long, Event>()
        for ((row, event) in existing) {
            // Fremdes, Weggefallenes und Doppeltes
            val target = event?.let { open.remove(it.id) }
            if (target == null) delete += row else if (target != event) update[row] = target
        }
        return Changes(delete, update, open.values.toList())
    }

    private fun account(app: Context) =
        Account(ACCOUNT_NAME, app.getString(R.string.calendar_account_type))

    /** Nur als „Sync-Adapter“ des Kontos lässt sich ein Kalender anlegen. */
    private fun Uri.asOwner(account: Account): Uri = buildUpon()
        .appendQueryParameter(CalendarContract.CALLER_IS_SYNCADAPTER, "true")
        .appendQueryParameter(Calendars.ACCOUNT_NAME, account.name)
        .appendQueryParameter(Calendars.ACCOUNT_TYPE, account.type)
        .build()

    private fun write(app: Context, events: List<Event>) {
        if (!hasPermission(app)) throw SecurityException()
        val account = account(app)
        // Gibt es das Konto schon, ändert das nichts.
        AccountManager.get(app).addAccountExplicitly(account, null, null)
        ContentResolver.setIsSyncable(account, CalendarContract.AUTHORITY, 1)
        ContentResolver.setSyncAutomatically(account, CalendarContract.AUTHORITY, true)

        val calendar = findCalendar(app, account) ?: createCalendar(app, account)
        val uri = Events.CONTENT_URI.asOwner(account)
        val changes = changes(readEvents(app, calendar), events)
        val operations = ArrayList<ContentProviderOperation>()
        changes.delete.forEach {
            operations += ContentProviderOperation
                .newDelete(ContentUris.withAppendedId(uri, it)).build()
        }
        changes.update.forEach { (row, event) ->
            operations += ContentProviderOperation
                .newUpdate(ContentUris.withAppendedId(uri, row))
                .withValues(values(event)).build()
        }
        changes.insert.forEach {
            operations += ContentProviderOperation.newInsert(uri)
                .withValues(values(it))
                .withValue(Events.CALENDAR_ID, calendar)
                .withValue(Events._SYNC_ID, it.id).build()
        }
        operations.chunked(BATCH).forEach {
            app.contentResolver.applyBatch(CalendarContract.AUTHORITY, ArrayList(it))
        }
    }

    private fun values(event: Event) = ContentValues().apply {
        put(Events.TITLE, event.title)
        put(Events.DTSTART, event.start)
        put(Events.DTEND, event.end)
        put(Events.ALL_DAY, 1)
        put(Events.EVENT_TIMEZONE, "UTC")
        put(Events.DESCRIPTION, event.note)
        put(
            Events.AVAILABILITY,
            if (event.busy) Events.AVAILABILITY_BUSY else Events.AVAILABILITY_FREE,
        )
    }

    private fun findCalendar(app: Context, account: Account): Long? =
        app.contentResolver.query(
            Calendars.CONTENT_URI,
            arrayOf(Calendars._ID),
            "${Calendars.ACCOUNT_NAME} = ? AND ${Calendars.ACCOUNT_TYPE} = ?",
            arrayOf(account.name, account.type),
            null,
        )?.use { if (it.moveToFirst()) it.getLong(0) else null }

    private fun createCalendar(app: Context, account: Account): Long {
        val values = ContentValues().apply {
            put(Calendars.ACCOUNT_NAME, account.name)
            put(Calendars.ACCOUNT_TYPE, account.type)
            put(Calendars.OWNER_ACCOUNT, account.name)
            put(Calendars.NAME, CALENDAR_NAME)
            put(Calendars.CALENDAR_DISPLAY_NAME, CALENDAR_NAME)
            put(Calendars.CALENDAR_COLOR, COLOR)
            put(Calendars.CALENDAR_ACCESS_LEVEL, Calendars.CAL_ACCESS_READ)
            put(Calendars.VISIBLE, 1)
            put(Calendars.SYNC_EVENTS, 1)
        }
        val uri = app.contentResolver.insert(Calendars.CONTENT_URI.asOwner(account), values)
        return ContentUris.parseId(checkNotNull(uri) { "Kalender nicht angelegt" })
    }

    private fun readEvents(app: Context, calendar: Long): List<Pair<Long, Event?>> {
        val rows = mutableListOf<Pair<Long, Event?>>()
        app.contentResolver.query(
            Events.CONTENT_URI,
            arrayOf(
                Events._ID, Events._SYNC_ID, Events.TITLE, Events.DTSTART,
                Events.DTEND, Events.DESCRIPTION, Events.AVAILABILITY,
            ),
            "${Events.CALENDAR_ID} = ?",
            arrayOf(calendar.toString()),
            null,
        )?.use {
            while (it.moveToNext()) {
                rows += it.getLong(0) to it.getString(1)?.let { id ->
                    Event(
                        id = id,
                        title = it.getString(2) ?: "",
                        start = it.getLong(3),
                        end = it.getLong(4),
                        note = it.getString(5),
                        busy = it.getInt(6) == Events.AVAILABILITY_BUSY,
                    )
                }
            }
        }
        return rows
    }

    private fun remove(app: Context) {
        val account = account(app)
        // Ohne Berechtigung räumt Android auf, sobald das Konto weg ist.
        if (hasPermission(app)) {
            findCalendar(app, account)?.let {
                app.contentResolver.delete(
                    ContentUris.withAppendedId(Calendars.CONTENT_URI.asOwner(account), it),
                    null,
                    null,
                )
            }
        }
        AccountManager.get(app).removeAccountExplicitly(account)
    }
}
