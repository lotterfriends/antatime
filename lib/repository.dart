import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_android/shared_preferences_android.dart';

import 'absence_calendar.dart';
import 'absence_sort.dart';
import 'auto_break.dart';
import 'auto_track.dart';
import 'models.dart';
import 'presence.dart';
import 'tray_icon_style.dart';
import 'sync/cross_tab_lock.dart';
import 'sync/sync_records.dart';
import 'sync/sync_service.dart';

/// Persistenz über SharedPreferences (Android/iOS nativ, im Browser
/// localStorage). Ohne Cache, damit Änderungen aus dem Hintergrund
/// (Benachrichtigungs-Aktionen) sofort sichtbar sind.
///
/// Auf Android liegen die Daten in der SharedPreferences-Datei „antatime“,
/// damit die native Benachrichtigung (TrackingStore.kt) sie direkt lesen und
/// ändern kann.
class Repository implements SyncStore {
  Repository() : _prefs = SharedPreferencesAsync(options: _options);

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static SharedPreferencesOptions get _options => _isAndroid
      ? const SharedPreferencesAsyncAndroidOptions(
          backend: SharedPreferencesAndroidBackendLibrary.SharedPreferences,
          originalSharedPreferencesOptions:
              AndroidSharedPreferencesStoreOptions(fileName: 'antatime'),
        )
      : const SharedPreferencesOptions();

  final SharedPreferencesAsync _prefs;

  static const _kSessions = 'sessions';
  static const _kAbsences = 'absences';

  /// Schulferien und Schließzeiten, siehe [AppData.closures].
  static const _kClosures = 'closures';
  static const _kSettings = 'settings';

  /// Projekte, siehe [AppData.projects].
  static const _kProjects = 'projects';

  /// Tag (yyyy-MM-dd), an dem in der Benachrichtigung „Feierabend“ gedrückt
  /// wurde. Bis zum nächsten Start bleibt die Benachrichtigung dann aus.
  static const _kStoppedDay = 'notificationStoppedDay';

  /// Zeiterfassung beim Programmstart beginnen (nur dieses Gerät, siehe
  /// [AutoTrack]).
  static const _kAutoTrack = 'autoTrack';

  /// Spätester automatischer Start in Minuten nach Mitternacht (nur dieses
  /// Gerät, siehe [shouldAutoTrack]); fehlt = ohne Begrenzung.
  static const _kAutoTrackUntil = 'autoTrackUntil';

  /// Stand der automatischen Pause: `yyyy-MM-dd:<AutoBreakStep.name>` (nur
  /// dieses Gerät, siehe `applyAutoBreak`).
  static const _kAutoBreakDay = 'autoBreakDay';

  /// Bis wann nicht nach vergessenem Feierabend gefragt wird (ms, nur dieses
  /// Gerät, siehe `forgottenStop`).
  static const _kForgottenSnooze = 'forgottenSnooze';

  /// Darstellung des Tray-Symbols (nur dieses Gerät, siehe [TrayIconStyle]).
  static const _kTrayIconStyle = 'trayIconStyle';

  /// Hell/dunkel (nur dieses Gerät): `light` oder `dark`, fehlt = wie das
  /// System.
  static const _kThemeMode = 'themeMode';

  /// Reihenfolge der Abwesenheiten in der Liste (nur dieses Gerät).
  static const _kAbsenceSort = 'absenceSort';

  /// Ansicht der Abwesenheiten (nur dieses Gerät): `list` = Liste, fehlt =
  /// Jahresansicht.
  static const _kAbsenceView = 'absenceView';

  /// Urlaubsanspruch früherer Versionen (nur dieses Gerät); wird einmalig
  /// in die Einstellungen übernommen ([Settings.vacationEntitlement]).
  static const _kVacationDays = 'vacationDays';

  /// Sync im Hintergrund (nur dieses Gerät, Android): `off` = aus, fehlt = an.
  static const _kBackgroundSync = 'backgroundSync';

  /// Drehendes Symbol in der Statusleiste bei laufender Zeit (nur dieses
  /// Gerät, Android): `on` = an, fehlt = aus. Wird von der nativen
  /// Benachrichtigung direkt gelesen (TrackingStore.kt).
  static const _kAnimatedStatusIcon = 'animatedStatusIcon';

  /// Daten mit der Gerätesicherung ins Google-Konto (nur dieses Gerät,
  /// Android): `on` = an, fehlt = aus. Wird vom nativen Teil direkt gelesen
  /// (DataBackupAgent.kt).
  static const _kCloudBackup = 'cloudBackup';

  /// Kalender „Abwesenheiten“ auf dem Gerät (nur dieses Gerät, Android),
  /// siehe [AbsenceCalendarConfig]; fehlt = aus.
  static const _kAbsenceCalendar = 'absenceCalendar';

  /// Sync-Zustand (Code, Server, Snapshot), siehe lib/sync/.
  static const _kSync = 'sync';

  /// Arbeitsort und Arbeits-WLAN (nur dieses Gerät, Android), siehe
  /// [PresenceConfig]. Wird weder synchronisiert noch exportiert.
  static const _kPresence = 'presence';

  /// Angezeigte Frage zum Arbeitsort (iOS): `start` oder `stop`. Gespeichert,
  /// weil die Frage auch eine Engine ohne Oberfläche stellen kann und die
  /// später geöffnete App sie dann entfernen muss.
  static const _kPresenceAsked = 'presenceAsked';

  /// Name im Kopf des PDF-Monatsberichts (nur dieses Gerät).
  static const _kReportName = 'reportName';

  /// Steht die Ersteinrichtung noch aus (nur dieses Gerät)? Fehlt der
  /// Eintrag, wird er beim ersten Aufruf festgelegt (siehe [setupPending]).
  static const _kSetupPending = 'setupPending';

  /// Steht die Ersteinrichtung aus? Beim allerersten Start (noch keine
  /// Einstellungen, Arbeitszeiten oder Synchronisation gespeichert) ja –
  /// bis sie mit [saveSetupDone] abgeschlossen oder übersprungen wird.
  /// Nach dem Zurücksetzen ([clear]) steht sie erneut aus.
  /// Bestehende Installationen bekommen sie nie zu sehen. Vor [load]
  /// aufrufen.
  Future<bool> setupPending() async {
    if (await _prefs.getBool(_kSetupPending) case final pending?) {
      if (!pending || !await _inUse()) return pending;
      // Nach dem Zurücksetzen in einem anderen Browser-Tab schon ohne die
      // Einrichtung weitergearbeitet.
      await saveSetupDone();
      return false;
    }
    await _migrate();
    var fresh = true;
    for (final key in [_kSettings, _kSessions, _kAbsences, _kSync]) {
      if (await _prefs.containsKey(key)) fresh = false;
    }
    await _prefs.setBool(_kSetupPending, fresh);
    return fresh;
  }

  Future<void> saveSetupDone() => _prefs.setBool(_kSetupPending, false);

  /// Gibt es Einträge, einen Sync oder geänderte Einstellungen? Die
  /// Standardwerte zählen nicht, die legt schon [load] ab.
  Future<bool> _inUse() async {
    if (await _prefs.containsKey(_kSync)) return true;
    for (final key in [_kSessions, _kAbsences, _kClosures, _kProjects]) {
      final raw = await _prefs.getString(key);
      if (raw != null && (jsonDecode(raw) as List).isNotEmpty) return true;
    }
    final raw = await _prefs.getString(_kSettings);
    if (raw == null) return false;
    final stored = Settings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    // Der Erfassungsbeginn ist im Standard der Tag des ersten Ladens.
    return jsonEncode(stored.toJson()) !=
        jsonEncode(Settings(startDate: stored.startDate).toJson());
  }

  Future<void> _lock = Future.value();

  /// Führt [action] exklusiv aus (App-Änderungen und Sync nacheinander,
  /// im Browser auch über mehrere Tabs hinweg).
  @override
  Future<T> exclusive<T>(Future<T> Function() action) {
    final result =
        _lock.then((_) => crossTabLock('antatime-data', action));
    _lock = result.then((_) {}, onError: (_) {});
    return result;
  }

  @override
  Future<String?> loadSyncState() => _prefs.getString(_kSync);

  @override
  Future<void> saveSyncState(String? json) =>
      json == null ? _prefs.remove(_kSync) : _prefs.setString(_kSync, json);

  static const exportFormat = 'antatime-backup';
  static const exportVersion = 1;

  bool _migrated = false;

  /// Übernimmt Daten aus dem früheren Speicherort (DataStore) einmalig.
  Future<void> _migrate() async {
    if (_migrated || !_isAndroid) return;
    _migrated = true;
    if (await _prefs.containsKey(_kSettings)) return;
    final old = SharedPreferencesAsync();
    for (final key in [_kSessions, _kAbsences, _kSettings]) {
      final v = await old.getString(key);
      if (v != null) await _prefs.setString(key, v);
    }
  }

  @override
  Future<AppData> load() async {
    await _migrate();
    final sessionsRaw = await _prefs.getString(_kSessions);
    _loadedSessions = sessionsRaw;
    final absencesRaw = await _prefs.getString(_kAbsences);
    final settingsRaw = await _prefs.getString(_kSettings);
    final closuresRaw = await _prefs.getString(_kClosures);
    final projectsRaw = await _prefs.getString(_kProjects);

    final data = AppData(
      projects: projectsRaw == null ? [] : _projectsFrom(jsonDecode(projectsRaw)),
      closures: closuresRaw == null ? [] : _closuresFrom(jsonDecode(closuresRaw)),
      sessions: sessionsRaw == null ? [] : _sessionsFrom(jsonDecode(sessionsRaw)),
      absences: absencesRaw == null ? [] : _absencesFrom(jsonDecode(absencesRaw)),
      settings: settingsRaw == null
          ? Settings()
          : Settings.fromJson(jsonDecode(settingsRaw) as Map<String, dynamic>),
    );
    data.sortProjectList();
    if (settingsRaw == null) await saveSettings(data.settings);
    return data;
  }

  static List<WorkSession> _sessionsFrom(Object? json) => (json as List)
      .map((e) => WorkSession.fromJson(e as Map<String, dynamic>))
      .toList();

  static List<Absence> _absencesFrom(Object? json) => (json as List)
      .map((e) => Absence.fromJson(e as Map<String, dynamic>))
      .toList();

  /// Projekte, noch ohne die Reihenfolge aus den Einstellungen (siehe
  /// [AppData.sortProjectList]).
  static List<Project> _projectsFrom(Object? json) => (json as List)
      .map((e) => Project.fromJson(e as Map<String, dynamic>))
      .toList();

  /// Wie [_absencesFrom], aber immer als Ferien/Schließzeit.
  static List<Absence> _closuresFrom(Object? json) => [
        for (final a in _absencesFrom(json))
          Absence(
              id: a.id,
              type: AbsenceType.closure,
              from: a.from,
              to: a.to,
              note: a.note),
      ];

  /// Arbeitszeiten, wie sie zuletzt geladen bzw. gespeichert wurden (roh).
  String? _loadedSessions;

  static const _native = MethodChannel('antatime/notification');

  static String _encodeSessions(List<WorkSession> sessions) =>
      jsonEncode(sessions.map((s) => s.toJson()).toList());

  /// Speichert die Arbeitszeiten.
  ///
  /// Auf Android kann die native Benachrichtigung (TrackingStore.kt) sie
  /// jederzeit ändern – an [exclusive] vorbei. Deshalb wird dort nur
  /// gespeichert, wenn noch der geladene Stand vorliegt (atomar im nativen
  /// Teil). Sonst werden beide Änderungen zusammengeführt (siehe
  /// [rebaseSessions]) und erneut versucht.
  Future<void> saveSessions(List<WorkSession> sessions) async {
    if (!_isAndroid) {
      final raw = _encodeSessions(sessions);
      await _prefs.setString(_kSessions, raw);
      _loadedSessions = raw;
      return;
    }
    var ours = sessions;
    for (var attempt = 0; attempt < 5; attempt++) {
      final raw = _encodeSessions(ours);
      final bool? ok;
      try {
        ok = await _native
            .invokeMethod<bool>('casSessions', [_loadedSessions, raw]);
      } on MissingPluginException {
        // Ohne Activity (kein Kanal) gibt es auch keine native Aktion.
        await _prefs.setString(_kSessions, raw);
        _loadedSessions = raw;
        return;
      }
      if (ok == true) {
        _loadedSessions = raw;
        return;
      }
      final current = await _prefs.getString(_kSessions);
      ours = rebaseSessions(
        base: _parseSessions(_loadedSessions),
        theirs: _parseSessions(current),
        ours: ours,
      );
      _loadedSessions = current;
    }
    throw StateError('Arbeitszeiten konnten nicht gespeichert werden.');
  }

  /// Zeitpunkte, zu denen die Android-Benachrichtigung Arbeitszeiten
  /// geändert hat (ID → ms); werden dabei gelöscht. Siehe
  /// [SyncState.diffLocal].
  Future<Map<String, int>> takeNativeChanges() async {
    if (!_isAndroid) return const {};
    try {
      final m = await _native.invokeMapMethod<String, Object?>(
          'takeNativeChanges');
      return {
        for (final e in (m ?? const {}).entries)
          if (e.value is num) e.key: (e.value as num).toInt(),
      };
    } on MissingPluginException {
      return const {};
    }
  }

  static List<WorkSession> _parseSessions(String? raw) =>
      raw == null ? [] : _sessionsFrom(jsonDecode(raw));

  /// Führt eigene Änderungen ([ours], ausgehend von [base]) mit denen eines
  /// anderen Schreibers ([theirs], z. B. Start/Pause in der Benachrichtigung)
  /// zusammen – je Arbeitszeit. Haben beide dieselbe geändert, gewinnt
  /// [theirs]: Das ist die jüngste Aktion des Nutzers.
  static List<WorkSession> rebaseSessions({
    required List<WorkSession> base,
    required List<WorkSession> theirs,
    required List<WorkSession> ours,
  }) {
    Map<String, String> byId(List<WorkSession> l) =>
        {for (final s in l) s.id: jsonEncode(s.toJson())};
    final b = byId(base), t = byId(theirs), o = byId(ours);
    final result = <WorkSession>[];
    for (final id in {...b.keys, ...t.keys, ...o.keys}) {
      final pick = o[id] == b[id] ? t[id] : (t[id] == b[id] ? o[id] : t[id]);
      if (pick != null) {
        result.add(
            WorkSession.fromJson(jsonDecode(pick) as Map<String, dynamic>));
      }
    }
    return result..sort((a, b) => a.start.compareTo(b.start));
  }

  Future<void> saveAbsences(List<Absence> absences) => _prefs.setString(
      _kAbsences, jsonEncode(absences.map((a) => a.toJson()).toList()));

  Future<void> saveSettings(Settings settings) =>
      _prefs.setString(_kSettings, jsonEncode(settings.toJson()));

  @override
  Future<void> saveAll(AppData data) async {
    await saveSessions(data.sessions);
    await saveAbsences(data.absences);
    await saveClosures(data.closures);
    await saveProjects(data.projects);
    await saveSettings(data.settings);
  }

  Future<void> saveProjects(List<Project> projects) => projects.isEmpty
      ? _prefs.remove(_kProjects)
      : _prefs.setString(
          _kProjects, jsonEncode(projects.map((p) => p.toJson()).toList()));

  Future<void> saveClosures(List<Absence> closures) => closures.isEmpty
      ? _prefs.remove(_kClosures)
      : _prefs.setString(
          _kClosures, jsonEncode(closures.map((a) => a.toJson()).toList()));

  /// App zurücksetzen: löscht alle Arbeitszeiten, Abwesenheiten und
  /// Einstellungen dieses Geräts – auch die, die nur hier gelten. Der
  /// Sync-Zustand bleibt (den beendet vorher [SyncService.disable], sonst
  /// würde das Löschen an die anderen Geräte verteilt). Danach steht die
  /// Ersteinrichtung wieder aus.
  Future<void> clear() async {
    for (final key in const [
      _kSessions,
      _kAbsences,
      _kClosures,
      _kProjects,
      _kSettings,
      _kStoppedDay,
      _kAutoTrack,
      _kAutoTrackUntil,
      _kAutoBreakDay,
      _kForgottenSnooze,
      _kTrayIconStyle,
      _kThemeMode,
      _kAbsenceSort,
      _kAbsenceView,
      _kVacationDays,
      _kBackgroundSync,
      _kAnimatedStatusIcon,
      _kCloudBackup,
      _kAbsenceCalendar,
      _kPresence,
      _kPresenceAsked,
      _kReportName,
    ]) {
      await _prefs.remove(key);
    }
    await _prefs.setBool(_kSetupPending, true);
    _loadedSessions = null;
  }

  Future<PresenceConfig> loadPresence() async =>
      PresenceConfig.decode(await _prefs.getString(_kPresence));

  /// Fragt gerade eine Benachrichtigung zum Arbeitsort, ob gestartet
  /// (`true`) bzw. beendet (`false`) werden soll? `null` = keine Frage.
  Future<bool?> loadPresenceAsked() async =>
      switch (await _prefs.getString(_kPresenceAsked)) {
        'start' => true,
        'stop' => false,
        _ => null,
      };

  Future<void> savePresenceAsked(bool? start) => start == null
      ? _prefs.remove(_kPresenceAsked)
      : _prefs.setString(_kPresenceAsked, start ? 'start' : 'stop');

  Future<void> savePresence(PresenceConfig config) {
    final raw = config.encode();
    return raw == null
        ? _prefs.remove(_kPresence)
        : _prefs.setString(_kPresence, raw);
  }

  Future<AutoTrack> loadAutoTrack() async =>
      AutoTrack.byName(await _prefs.getString(_kAutoTrack));

  Future<void> saveAutoTrack(AutoTrack mode) => mode == AutoTrack.off
      ? _prefs.remove(_kAutoTrack)
      : _prefs.setString(_kAutoTrack, mode.name);

  Future<int?> loadAutoTrackUntil() async {
    final v = int.tryParse(await _prefs.getString(_kAutoTrackUntil) ?? '');
    return v != null && v >= 0 && v < 24 * 60 ? v : null;
  }

  Future<void> saveAutoTrackUntil(int? minutes) => minutes == null
      ? _prefs.remove(_kAutoTrackUntil)
      : _prefs.setString(_kAutoTrackUntil, '$minutes');

  Future<TrayIconStyle> loadTrayIconStyle() async =>
      TrayIconStyle.byName(await _prefs.getString(_kTrayIconStyle));

  Future<void> saveTrayIconStyle(TrayIconStyle style) =>
      style == TrayIconStyle.color
          ? _prefs.remove(_kTrayIconStyle)
          : _prefs.setString(_kTrayIconStyle, style.name);

  Future<AbsenceSort> loadAbsenceSort() async =>
      AbsenceSort.byName(await _prefs.getString(_kAbsenceSort));

  Future<void> saveAbsenceSort(AbsenceSort sort) => sort == AbsenceSort.newest
      ? _prefs.remove(_kAbsenceSort)
      : _prefs.setString(_kAbsenceSort, sort.name);

  /// Name für den PDF-Monatsbericht; leer, wenn noch keiner eingegeben.
  Future<String> loadReportName() async =>
      await _prefs.getString(_kReportName) ?? '';

  Future<void> saveReportName(String name) => name.trim().isEmpty
      ? _prefs.remove(_kReportName)
      : _prefs.setString(_kReportName, name.trim());

  /// Jahresansicht statt Liste; ohne Auswahl die Jahresansicht.
  Future<bool> loadAbsenceYearView() async =>
      await _prefs.getString(_kAbsenceView) != 'list';

  Future<void> saveAbsenceYearView(bool yearView) => yearView
      ? _prefs.remove(_kAbsenceView)
      : _prefs.setString(_kAbsenceView, 'list');

  /// Urlaubsanspruch früherer Versionen; `null` = keiner eingestellt.
  Future<int?> loadLegacyVacationDays() => _prefs.getInt(_kVacationDays);

  Future<void> removeLegacyVacationDays() => _prefs.remove(_kVacationDays);

  Future<ThemeMode> loadThemeMode() async {
    final v = await _prefs.getString(_kThemeMode);
    return ThemeMode.values.where((m) => m.name == v).firstOrNull ??
        ThemeMode.system;
  }

  Future<void> saveThemeMode(ThemeMode mode) => mode == ThemeMode.system
      ? _prefs.remove(_kThemeMode)
      : _prefs.setString(_kThemeMode, mode.name);

  Future<bool> loadBackgroundSync() async =>
      await _prefs.getString(_kBackgroundSync) != 'off';

  Future<void> saveBackgroundSync(bool enabled) => enabled
      ? _prefs.remove(_kBackgroundSync)
      : _prefs.setString(_kBackgroundSync, 'off');

  Future<bool> loadAnimatedStatusIcon() async =>
      await _prefs.getString(_kAnimatedStatusIcon) == 'on';

  Future<void> saveAnimatedStatusIcon(bool enabled) => enabled
      ? _prefs.setString(_kAnimatedStatusIcon, 'on')
      : _prefs.remove(_kAnimatedStatusIcon);

  Future<bool> loadCloudBackup() async =>
      await _prefs.getString(_kCloudBackup) == 'on';

  Future<void> saveCloudBackup(bool enabled) => enabled
      ? _prefs.setString(_kCloudBackup, 'on')
      : _prefs.remove(_kCloudBackup);

  Future<AbsenceCalendarConfig?> loadAbsenceCalendar() async =>
      AbsenceCalendarConfig.decode(await _prefs.getString(_kAbsenceCalendar));

  Future<void> saveAbsenceCalendar(AbsenceCalendarConfig? config) =>
      config == null
          ? _prefs.remove(_kAbsenceCalendar)
          : _prefs.setString(_kAbsenceCalendar, config.encode());

  /// Stand der automatischen Pause am Tag von [now].
  Future<AutoBreakStep> loadAutoBreakStep(DateTime now) async {
    final v = await _prefs.getString(_kAutoBreakDay) ?? '';
    final prefix = '${_dayKey(now)}:';
    if (!v.startsWith(prefix)) return AutoBreakStep.none;
    return AutoBreakStep.byName(v.substring(prefix.length));
  }

  Future<void> saveAutoBreakStep(DateTime now, AutoBreakStep step) =>
      step == AutoBreakStep.none
          ? _prefs.remove(_kAutoBreakDay)
          : _prefs.setString(_kAutoBreakDay, '${_dayKey(now)}:${step.name}');

  Future<DateTime?> loadForgottenSnooze() async {
    final ms = int.tryParse(await _prefs.getString(_kForgottenSnooze) ?? '');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> saveForgottenSnooze(DateTime until) => _prefs.setString(
      _kForgottenSnooze, '${until.millisecondsSinceEpoch}');

  /// Nach einem Start soll die Benachrichtigung wieder erscheinen.
  Future<void> clearStopped() => _prefs.remove(_kStoppedDay);

  static String _dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// „Feierabend“ für [now] merken (wie TrackingStore.stop auf Android).
  Future<void> markStopped(DateTime now) =>
      _prefs.setString(_kStoppedDay, _dayKey(now));

  /// Wurde heute „Feierabend“ gewählt (und seitdem nicht wieder gestartet)?
  Future<bool> stoppedOn(DateTime now) async =>
      await _prefs.getString(_kStoppedDay) == _dayKey(now);

  /// Start/Pause umschalten. Wird von App und Benachrichtigung genutzt.
  /// Gibt `true` zurück, wenn danach eine Arbeitszeit läuft.
  ///
  /// Mit [chooseProject] wird beim Start auf [projectId] gebucht (`null` =
  /// Standardprojekt). Ohne Auswahl geht es nach einer Pause im letzten
  /// Projekt weiter, sonst im Standardprojekt (siehe
  /// [AppData.autoProjectId], dafür [stoppedToday]); ein nach weniger als
  /// einer Minute fortgesetzter Abschnitt behält sein Projekt.
  static bool toggle(AppData data, DateTime now,
      {String? projectId,
      bool chooseProject = false,
      bool stoppedToday = false}) {
    final running = data.running;
    if (running != null) {
      running.end = now;
      return false;
    }
    // Pausen unter einer Minute ignorieren: den zuletzt beendeten Abschnitt
    // einfach fortsetzen statt einen neuen zu beginnen.
    WorkSession? last;
    for (final s in data.sessions) {
      if (s.end != null && (last == null || s.end!.isAfter(last.end!))) {
        last = s;
      }
    }
    if (last != null) {
      final gap = now.difference(last.end!);
      // Anderes Projekt gewählt: neuer Abschnitt, auch ohne Pause.
      if (!gap.isNegative &&
          gap < minBreak &&
          (!chooseProject || last.projectId == projectId)) {
        last.end = null;
        return true;
      }
    }
    data.sessions.add(WorkSession(
        id: newId(),
        start: now,
        projectId: chooseProject
            ? projectId
            : data.autoProjectId(now, stoppedToday: stoppedToday)));
    return true;
  }

  /// Löscht die Pause zwischen [beforeId] und [afterId]: Der frühere
  /// Abschnitt reicht danach bis zum Ende des späteren (läuft also weiter,
  /// falls dieser noch läuft), der spätere wird entfernt. Notizen werden
  /// zusammengeführt. Gibt `false` zurück, wenn einer fehlt.
  ///
  /// Sind beide auf verschiedene Projekte gebucht ([sameProject]), bleiben
  /// sie getrennt – sonst wanderte die Zeit des späteren ins Projekt des
  /// früheren: Der frühere reicht dann nur bis zum Beginn des späteren.
  static bool mergeSessions(AppData data, String beforeId, String afterId) {
    final before = data.sessions.where((s) => s.id == beforeId).firstOrNull;
    final after = data.sessions.where((s) => s.id == afterId).firstOrNull;
    if (before == null || after == null || before == after) return false;
    if (!data.sameProject(before, after)) {
      before.end = after.start;
      return true;
    }
    before.end = after.end;
    final notes = [before.note, after.note]
        .where((n) => n != null && n.trim().isNotEmpty)
        .toList();
    before.note = notes.isEmpty ? null : notes.join('\n');
    data.sessions.remove(after);
    return true;
  }

  /// Alle Daten und Einstellungen als JSON-Text (Export).
  static String exportJson(AppData data, {DateTime? now}) =>
      const JsonEncoder.withIndent('  ').convert({
        'format': exportFormat,
        'version': exportVersion,
        'exportedAt': (now ?? DateTime.now()).toIso8601String(),
        'settings': data.settings.toJson(),
        'sessions': data.sessions.map((s) => s.toJson()).toList(),
        'absences': data.absences.map((a) => a.toJson()).toList(),
        // Ältere Versionen kennen das Feld nicht und übergehen es.
        if (data.closures.isNotEmpty)
          'closures': data.closures.map((a) => a.toJson()).toList(),
        if (data.projects.isNotEmpty)
          'projects': data.projects.map((p) => p.toJson()).toList(),
      });

  /// Liest einen Export. Wirft [FormatException] bei ungültigem Inhalt.
  static AppData importJson(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw const FormatException('Die Datei ist kein gültiges JSON.');
    }
    if (json is! Map<String, dynamic> || json['format'] != exportFormat) {
      throw const FormatException('Die Datei ist kein AnTaTime-Export.');
    }
    final version = json['version'];
    if (version is! int || version > exportVersion) {
      throw const FormatException(
          'Der Export stammt aus einer neueren App-Version.');
    }
    try {
      final settings = json['settings'];
      final data = AppData(
        sessions: _sessionsFrom(json['sessions'] ?? const []),
        absences: _absencesFrom(json['absences'] ?? const []),
        closures: _closuresFrom(json['closures'] ?? const []),
        projects: _projectsFrom(json['projects'] ?? const []),
        settings: settings == null
            ? Settings()
            : Settings.fromJson(settings as Map<String, dynamic>),
      );
      data.sessions.sort((a, b) => a.start.compareTo(b.start));
      data.absences.sort((a, b) => b.from.compareTo(a.from));
      data.closures.sort((a, b) => b.from.compareTo(a.from));
      data.sortProjectList();
      return data;
    } catch (_) {
      throw const FormatException('Die Datei enthält ungültige Einträge.');
    }
  }
}
