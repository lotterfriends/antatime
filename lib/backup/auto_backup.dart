import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models.dart';
import '../repository.dart';
import 'backup_store.dart';
import 'platform_backup_store.dart';

/// Eine gespeicherte Sicherung.
class BackupEntry {
  const BackupEntry(this.name, this.at, {required this.beforeReplace});

  final String name;

  /// Zeitpunkt der Sicherung.
  final DateTime at;

  /// Vor einem Import oder dem Wiederherstellen angelegt (sonst
  /// wöchentlich).
  final bool beforeReplace;

  static final _pattern = RegExp(
      r'^antatime-(\d{4})(\d\d)(\d\d)-(\d\d)(\d\d)(\d\d)Z(-vorher)?\.json$');

  /// In UTC, damit der Zeitpunkt auch nach einem Wechsel der Zeitzone
  /// stimmt.
  static String nameFor(DateTime time, {required bool beforeReplace}) {
    final at = time.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return 'antatime-${at.year.toString().padLeft(4, '0')}${two(at.month)}'
        '${two(at.day)}-${two(at.hour)}${two(at.minute)}${two(at.second)}Z'
        '${beforeReplace ? '-vorher' : ''}.json';
  }

  /// `null`, wenn [name] keine Sicherung bezeichnet.
  static BackupEntry? tryParse(String name) {
    final m = _pattern.firstMatch(name);
    if (m == null) return null;
    int part(int i) => int.parse(m[i]!);
    return BackupEntry(name,
        DateTime.utc(part(1), part(2), part(3), part(4), part(5), part(6))
            .toLocal(),
        beforeReplace: m[7] != null);
  }
}

/// Automatische Sicherungen auf diesem Gerät: jede Woche eine, dazu eine vor
/// jedem Import und Wiederherstellen. Sie schützen vor versehentlichem
/// Löschen, das der Sync sonst auf alle Geräte überträgt.
class AutoBackup {
  AutoBackup(this._store);

  /// `null`, wo es keine automatischen Sicherungen gibt (Browser).
  static AutoBackup? platform() {
    final store = platformBackupStore();
    return store == null ? null : AutoBackup(store);
  }

  final BackupStore _store;

  Future<void> _lock = Future.value();

  /// Schreiben und Löschen nacheinander: Sonst könnte z. B. eine gerade
  /// laufende Sicherung das Zurücksetzen überleben.
  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _lock.then((_) => action());
    _lock = result.then((_) {}, onError: (_) {});
    return result;
  }

  static const interval = Duration(days: 7);

  /// So viele wöchentliche Sicherungen werden aufgehoben …
  static const keepWeekly = 5;

  /// … und so viele, die vor einem Import oder Wiederherstellen entstanden.
  static const keepBeforeReplace = 3;

  /// Alle Sicherungen, die neueste zuerst.
  Future<List<BackupEntry>> list() async => [
        for (final name in await _store.names()) ?BackupEntry.tryParse(name),
      ]..sort((a, b) => b.at.compareTo(a.at));

  Future<String> read(BackupEntry entry) => _store.read(entry.name);

  /// Legt die wöchentliche Sicherung an, wenn die letzte mindestens
  /// [interval] alt ist. Hat sich seitdem nichts geändert, bleibt es bei der
  /// letzten – sonst verdrängten lauter gleiche die älteren.
  ///
  /// Ohne Einträge gibt es nichts zu sichern – und nach einem versehentlichen
  /// Leeren soll nichts die guten Sicherungen verdrängen.
  Future<bool> runIfDue(AppData data, DateTime now) => _exclusive(() async {
        if (_isEmpty(data)) return false;
        // Sicherungen aus der Zukunft (die Uhr ging einmal vor) zählen nicht.
        final last = (await list())
            .where((e) => !e.beforeReplace && !e.at.isAfter(now))
            .firstOrNull;
        if (last != null) {
          if (now.difference(last.at) < interval) return false;
          if (await _sameContent(last, data)) return false;
        }
        await _save(data, now, beforeReplace: false);
        return true;
      });

  /// Sichert [data] sofort, bevor sie ersetzt werden – auch ohne Einträge,
  /// wegen der Einstellungen.
  Future<void> saveBeforeReplace(AppData data, DateTime now) =>
      _exclusive(() => _save(data, now, beforeReplace: true));

  /// Sichert und entfernt danach überzählige Sicherungen. Nur das Schreiben
  /// selbst darf scheitern lassen: Eine alte Datei, die sich nicht löschen
  /// lässt, macht die neue Sicherung nicht ungültig.
  Future<void> _save(AppData data, DateTime now,
      {required bool beforeReplace}) async {
    final name = BackupEntry.nameFor(now, beforeReplace: beforeReplace);
    await _store.write(name, Repository.exportJson(data, now: now));
    try {
      final others = (await list())
          .where((e) => e.beforeReplace == beforeReplace && e.name != name)
          .toList();
      final keep = beforeReplace ? keepBeforeReplace : keepWeekly;
      // Solche aus der Zukunft zuerst entfernen, sonst verdrängten sie auf
      // Dauer die richtig datierten.
      final ordered = [
        ...others.where((e) => !e.at.isAfter(now)),
        ...others.where((e) => e.at.isAfter(now)),
      ];
      await _deleteAll([
        for (final old in ordered.skip(keep - 1)) old.name,
        ...(await _store.names()).where(_isPartial),
      ]);
    } catch (e) {
      debugPrint('Alte Sicherungen aufräumen: $e');
    }
  }

  /// Rest einer abgebrochenen Sicherung (siehe `FileBackupStore.write`).
  static bool _isPartial(String name) =>
      name.startsWith('antatime-') && name.endsWith('.part');

  /// Löscht alle Sicherungen (App zurücksetzen), auch abgebrochene. Wirft
  /// erst, nachdem alle versucht wurden.
  Future<void> clear() => _exclusive(() async => _deleteAll([
        for (final name in await _store.names())
          if (_isPartial(name) || BackupEntry.tryParse(name) != null) name,
      ]));

  Future<void> _deleteAll(List<String> names) async {
    Object? error;
    for (final name in names) {
      try {
        await _store.delete(name);
      } catch (e) {
        error = e;
      }
    }
    if (error != null) throw error;
  }

  static bool _isEmpty(AppData d) =>
      d.sessions.isEmpty &&
      d.absences.isEmpty &&
      d.closures.isEmpty &&
      d.projects.isEmpty;

  Future<bool> _sameContent(BackupEntry entry, AppData data) async {
    String content(String json) => jsonEncode(
        (jsonDecode(json) as Map<String, dynamic>)..remove('exportedAt'));
    try {
      return content(await read(entry)) ==
          content(Repository.exportJson(data));
    } catch (_) {
      return false; // beschädigt oder nicht lesbar: neu sichern
    }
  }
}

/// Beendet eine Arbeitszeit, die beim Anlegen der Sicherung [backup] gerade
/// lief – sonst liefe sie nach dem Wiederherstellen seit damals. Sie endet,
/// wie sie in [current] beendet wurde (läuft sie dort noch, läuft sie
/// weiter), sonst zum Zeitpunkt der Sicherung [at].
void endRunningSessions(AppData backup, AppData current, DateTime at) {
  for (final s in backup.sessions.where((s) => s.end == null)) {
    final now = current.sessions.where((c) => c.id == s.id).firstOrNull;
    final end = now == null ? at : now.end;
    s.end = end != null && end.isBefore(s.start) ? s.start : end;
  }
}

/// Einträge einer Sicherung, die in den heutigen Daten fehlen.
class MissingEntries {
  MissingEntries._(this.sessions, this.absences, this.closures, this.projects);

  /// Was sich mit heutigen Einträgen überschneidet, fehlt nicht: Es wurde
  /// geändert, zusammengefasst oder neu erfasst.
  ///
  /// [backup] ist schon mit [endRunningSessions] vorbereitet.
  factory MissingEntries.of(AppData backup, AppData current, DateTime now) {
    Set<String> ids(Iterable<String> l) => l.toSet();
    final sessionIds = ids(current.sessions.map((s) => s.id));
    final absenceIds = ids(current.absences.map((a) => a.id));
    final closureIds = ids(current.closures.map((a) => a.id));

    // Ein gelöschtes und unter demselben Namen neu angelegtes Projekt kommt
    // nicht ein zweites Mal dazu; seine Arbeitszeiten zählen zum neuen.
    final projects = <Project>[];
    final renamed = <String, String>{};
    for (final p in backup.projects) {
      if (current.projectById(p.id) != null) continue;
      final name = p.name.trim().toLowerCase();
      final same = current.projects
          .where((c) => c.name.trim().toLowerCase() == name)
          .firstOrNull;
      if (same == null) {
        projects.add(p);
      } else {
        renamed[p.id] = same.id;
      }
    }

    return MissingEntries._(
      [
        for (final s in backup.sessions)
          if (!sessionIds.contains(s.id) &&
              !current.sessions.any((c) =>
                  s.start.isBefore(c.end ?? now) &&
                  c.start.isBefore(s.end ?? now)))
            s.copy()..projectId = renamed[s.projectId] ?? s.projectId,
      ],
      [
        for (final a in backup.absences)
          if (!absenceIds.contains(a.id) &&
              !current.absences.any(
                  (c) => !a.from.isAfter(c.to) && !c.from.isAfter(a.to)))
            a,
      ],
      [
        // Ferien dürfen sich überschneiden; nur dieselben nicht doppelt.
        for (final a in backup.closures)
          if (!closureIds.contains(a.id) &&
              !current.closures.any((c) => c.from == a.from && c.to == a.to))
            a,
      ],
      projects,
    );
  }

  final List<WorkSession> sessions;
  final List<Absence> absences;
  final List<Absence> closures;
  final List<Project> projects;

  bool get isEmpty =>
      sessions.isEmpty &&
      absences.isEmpty &&
      closures.isEmpty &&
      projects.isEmpty;

  /// Ergänzt [data] um die fehlenden Einträge.
  void addTo(AppData data) {
    data.sessions
      ..addAll(sessions)
      ..sort((a, b) => a.start.compareTo(b.start));
    data.absences
      ..addAll(absences)
      ..sort((a, b) => b.from.compareTo(a.from));
    data.closures
      ..addAll(closures)
      ..sort((a, b) => b.from.compareTo(a.from));
    data.projects.addAll(projects);
    data.sortProjectList();
  }

  /// Z. B. „3 Arbeitszeiten, 1 Abwesenheit“.
  String describe() => [
        for (final (n, one, many) in [
          (sessions.length, 'Arbeitszeit', 'Arbeitszeiten'),
          (absences.length, 'Abwesenheit', 'Abwesenheiten'),
          (closures.length, 'Ferien / Schließzeit', 'Ferien / Schließzeiten'),
          (projects.length, 'Projekt', 'Projekte'),
        ])
          if (n > 0) '$n ${n == 1 ? one : many}',
      ].join(', ');
}
