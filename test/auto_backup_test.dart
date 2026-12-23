import 'dart:io';

import 'package:antatime/app_state.dart';
import 'package:antatime/backup/auto_backup.dart';
import 'package:antatime/backup/platform_backup_store_io.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/sync/sync_records.dart';
import 'package:antatime/widgets/auto_backup_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'memory_backup_store.dart';

WorkSession _session(String id, int day, {int from = 8, int? to = 16}) =>
    WorkSession(
        id: id,
        start: DateTime(2026, 11, day, from),
        end: to == null ? null : DateTime(2026, 11, day, to));

Absence _absence(String id, int from, int to,
        [AbsenceType type = AbsenceType.vacation]) =>
    Absence(
        id: id,
        type: type,
        from: DateTime(2026, 11, from),
        to: DateTime(2026, 11, to));

AppData _data(List<WorkSession> sessions,
        {List<Absence>? absences,
        List<Absence>? closures,
        List<Project>? projects}) =>
    AppData(
        sessions: sessions,
        absences: absences ?? [],
        closures: closures ?? [],
        projects: projects ?? [],
        settings: Settings(startDate: DateTime(2026)));

void main() {
  late MemoryBackupStore store;
  late AutoBackup backups;

  setUpAll(() => initializeDateFormatting('de_DE'));
  setUp(() {
    store = MemoryBackupStore();
    backups = AutoBackup(store);
  });

  group('Wöchentliche Sicherung', () {
    final start = DateTime(2026, 11, 2, 9, 5, 7);

    test('erst nach sieben Tagen wieder', () async {
      expect(await backups.runIfDue(_data([_session('a', 2)]), start), isTrue);
      expect(store.files.keys,
          [BackupEntry.nameFor(start, beforeReplace: false)]);
      final changed = _data([_session('a', 2), _session('b', 3)]);
      expect(
          await backups.runIfDue(
              changed, start.add(const Duration(days: 6, hours: 23))),
          isFalse);
      expect(
          await backups.runIfDue(changed, start.add(const Duration(days: 7))),
          isTrue);
      final list = await backups.list();
      expect(list, hasLength(2));
      expect(list.last.at, start);
      expect(
          Repository.importJson(await backups.read(list.first))
              .sessions
              .map((s) => s.id),
          ['a', 'b']);
    });

    test('hebt die letzten fünf auf, fremde Dateien bleiben', () async {
      store.files['notiz.txt'] = 'x';
      for (var week = 0; week < 8; week++) {
        await backups.runIfDue(
            _data([for (var i = 0; i <= week; i++) _session('$i', i + 1)]),
            start.add(Duration(days: 7 * week)));
      }
      final list = await backups.list();
      expect(list, hasLength(AutoBackup.keepWeekly));
      expect(Repository.importJson(await backups.read(list.last)).sessions,
          hasLength(4));
      expect(store.files, contains('notiz.txt'));
    });

    test('nicht ohne Änderung und nicht ohne Einträge', () async {
      final data = _data([_session('a', 2)]);
      await backups.runIfDue(data, start);
      final later = start.add(const Duration(days: 30));
      expect(await backups.runIfDue(data, later), isFalse);
      expect(await backups.runIfDue(_data([]), later), isFalse);
      expect(await backups.list(), hasLength(1));
    });

    test('ist die letzte beschädigt, wird neu gesichert', () async {
      for (final broken in ['{kaputt', '[]']) {
        store.files
          ..clear()
          ..[BackupEntry.nameFor(start, beforeReplace: false)] = broken;
        expect(
            await backups.runIfDue(
                _data([_session('a', 2)]), start.add(const Duration(days: 8))),
            isTrue);
      }
    });

    test('Zeitpunkt steht in UTC im Namen', () {
      final at = DateTime.utc(2026, 11, 2, 16);
      final name = BackupEntry.nameFor(at.toLocal(), beforeReplace: false);
      expect(name, 'antatime-20261102-160000Z.json');
      expect(BackupEntry.tryParse(name)!.at.isAtSameMomentAs(at), isTrue);
    });

    test('eine Sicherung aus der Zukunft verdrängt keine anderen', () async {
      await backups.runIfDue(_data([_session('z', 1)]), DateTime(2027, 11, 2));
      for (var day = 0; day < 35; day++) {
        await backups.runIfDue(
            _data([for (var i = 0; i <= day; i++) _session('$i', i % 28 + 1)]),
            start.add(Duration(days: day)));
      }
      final list = await backups.list();
      expect(list, hasLength(5));
      expect(list.first.at, start.add(const Duration(days: 28)));
      expect(list.last.at, start);
    });

    test('gesperrte und abgebrochene Dateien', () async {
      for (var i = 0; i < 3; i++) {
        await backups.saveBeforeReplace(
            _data([]), start.add(Duration(hours: i)));
      }
      final oldest = (await backups.list()).last.name;
      store.locked.add(oldest);
      store.files['antatime-20261101-090507Z.json.part'] = 'halb';
      // Aufräumen scheitert, die Sicherung selbst nicht.
      await backups.saveBeforeReplace(
          _data([]), start.add(const Duration(hours: 5)));
      expect(store.files, hasLength(4));
      expect(store.files.keys.where((n) => n.endsWith('.part')), isEmpty);
      // Beim Zurücksetzen verschwindet trotzdem alles andere.
      await expectLater(backups.clear(), throwsA(isA<FileSystemException>()));
      expect(store.files.keys, [oldest]);
    });

    test('Sicherungen vor dem Ersetzen zählen getrennt', () async {
      await backups.runIfDue(_data([_session('a', 2)]), start);
      for (var i = 1; i <= 5; i++) {
        await backups.saveBeforeReplace(
            _data([_session('a', 2)]), start.add(Duration(hours: i)));
      }
      final list = await backups.list();
      expect(list.where((e) => e.beforeReplace),
          hasLength(AutoBackup.keepBeforeReplace));
      expect(list.where((e) => !e.beforeReplace), hasLength(1));
      // … und verschieben die nächste wöchentliche nicht.
      expect(
          await backups.runIfDue(_data([_session('b', 3)]),
              start.add(const Duration(days: 7))),
          isTrue);
    });
  });

  test('Dateien im Ordner der App', () async {
    final tmp = await Directory.systemTemp.createTemp('antatime');
    addTearDown(() => tmp.delete(recursive: true));
    final dir = Directory('${tmp.path}/backups');
    final files = AutoBackup(FileBackupStore(() async => dir));
    expect(await files.list(), isEmpty);
    for (var week = 0; week < 7; week++) {
      await files.runIfDue(_data([_session('$week', 2)]),
          DateTime(2026, 11, 2 + 7 * week, 9));
    }
    final list = await files.list();
    expect(list, hasLength(5));
    expect(await dir.list().length, 5);
    expect(Repository.importJson(await files.read(list.first)).sessions.single.id,
        '6');
    await files.clear();
    expect(await dir.list().length, 0);
  });

  group('Fehlende Einträge', () {
    final now = DateTime(2026, 11, 30, 12);

    test('ergänzt Gelöschtes, nicht Geändertes', () {
      final backup = _data(
        [_session('a', 2), _session('b', 3), _session('c', 4)],
        absences: [_absence('u', 9, 10), _absence('v', 12, 13)],
        closures: [_absence('f', 20, 25, AbsenceType.closure)],
      );
      final current = _data(
        // „c“ wurde gelöscht und neu erfasst, „n“ ist danach dazugekommen.
        [_session('a', 2, to: 17), _session('c2', 4, from: 9), _session('n', 5)],
        absences: [_absence('w', 13, 14, AbsenceType.sick)],
      );
      final missing = MissingEntries.of(backup, current, now);
      expect(missing.describe(),
          '1 Arbeitszeit, 1 Abwesenheit, 1 Ferien / Schließzeit');
      missing.addTo(current);
      expect(current.sessions.map((s) => s.id), ['a', 'b', 'c2', 'n']);
      expect(current.sessions.first.end!.hour, 17);
      expect(current.absences.map((a) => a.id), ['w', 'u']);
      expect(current.closures.map((a) => a.id), ['f']);
      expect(MissingEntries.of(backup, current, now).isEmpty, isTrue);
    });

    test('Projekte: gelöschte kommen zurück, gleichnamige nicht doppelt', () {
      final backup = _data(
        [
          _session('a', 2)..projectId = 'p',
          _session('b', 3)..projectId = 'q',
        ],
        projects: [Project(id: 'p', name: 'Kunde A'), Project(id: 'q', name: 'Intern')],
      );
      final current =
          _data([], projects: [Project(id: 'q2', name: 'intern')]);
      MissingEntries.of(backup, current, now).addTo(current);
      expect(current.projects.map((p) => p.id), unorderedEquals(['p', 'q2']));
      expect(current.sessions.map((s) => s.projectId), ['p', 'q2']);
    });

    test('damals laufende Arbeitszeit läuft nicht seitdem weiter', () {
      final at = DateTime(2026, 11, 2, 11);
      AppData backup() => _data([_session('a', 2, to: null)]);

      final gone = backup();
      endRunningSessions(gone, _data([]), at);
      expect(gone.sessions.single.end, at);

      final ended = backup();
      endRunningSessions(ended, _data([_session('a', 2)]), at);
      expect(ended.sessions.single.end, DateTime(2026, 11, 2, 16));

      final running = backup();
      endRunningSessions(running, backup(), at);
      expect(running.sessions.single.end, isNull);
    });
  });

  test('Zurückgeholtes setzt sich gegen die Löschung im Sync durch', () {
    final backup = _data([_session('a', 2)]);
    final current = _data([_session('a', 2)]);
    final sync = SyncState(url: 'x', code: 'y')..diffLocal(recordsOf(current));
    final name = 's:a';
    // Ein anderes Gerät hat gelöscht – mit etwas vorgehender Uhr.
    final deletedAt = DateTime.now().millisecondsSinceEpoch + 60000;
    sync.records[name]!.pending = false;
    sync.applyRemote(current, name, deletedAt, null, deleted: true);
    expect(current.sessions, isEmpty);

    MissingEntries.of(backup, current, DateTime.now()).addTo(current);
    sync.diffLocal(recordsOf(current));
    expect(sync.records[name]!.pending, isTrue);
    expect(sync.records[name]!.modified, greaterThan(deletedAt));
  });

  group('In der App', () {
    late AppState state;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      // Tests laufen als Android: Die native Seite nimmt alles hin.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('antatime/notification'), (call) async {
        switch (call.method) {
          case 'casSessions':
            await SharedPreferencesAsync()
                .setString('sessions', (call.arguments as List)[1] as String);
            return true;
          case 'takeNativeChanges':
            return <String, int>{};
          default:
            return null;
        }
      });
    });

    Future<void> open(AppData data) async {
      final repo = Repository();
      await repo.load();
      await repo.saveAll(data);
      state = AppState(repo, await repo.load(), backups: backups);
    }

    testWidgets('vor Änderungen anderer Geräte wird gesichert',
        (tester) async {
      await tester.runAsync(() async {
        await open(_data([_session('a', 2)]));
        state.sync.onRemoteData!(_data([]));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(state.data.sessions, isEmpty);
        final entry = (await backups.list()).single;
        expect(Repository.importJson(await backups.read(entry)).sessions,
            hasLength(1));
      });
      state.dispose();
    });

    testWidgets('schlägt das Sichern fehl, wird nichts ersetzt',
        (tester) async {
      await tester.runAsync(() async {
        await open(_data([_session('a', 2)]));
        store.full = true;
        await expectLater(
            state.restoreBackup(_data([_session('b', 3)]), DateTime(2026, 11, 4)),
            throwsA(isA<FileSystemException>()));
        expect((await Repository().load()).sessions.single.id, 'a');
      });
      state.dispose();
    });

    testWidgets('gescheiterte Sicherung wird am selben Tag nachgeholt',
        (tester) async {
      await tester.runAsync(() async {
        await open(_data([_session('a', 2)]));
        store.full = true;
        await state.backupIfDue();
        expect(await state.backupBeforeImport(), isFalse);
        store.full = false;
        await state.backupIfDue();
        expect(store.files, hasLength(1));
      });
      state.dispose();
    });

    testWidgets('Zurücksetzen löscht auch die Sicherungen', (tester) async {
      await tester.runAsync(() async {
        await open(_data([_session('a', 2)]));
        await state.backupIfDue();
        expect(store.files, hasLength(1));
        await state.resetApp();
        expect(store.files, isEmpty);
      });
      state.dispose();
    });

    Future<void> settle(WidgetTester tester) async {
      // Mehrere Runden: Die Schritte wechseln zwischen echter und Testzeit.
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }
    }

    Future<void> openBackup(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() async {
        await backups.runIfDue(_data([_session('a', 2), _session('b', 3)]),
            DateTime(2026, 11, 4, 9));
        await open(_data([_session('b', 3), _session('c', 5)]));
      });
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: AutoBackupTile())),
      ));
      await settle(tester);
      expect(find.textContaining('zuletzt am 04.11.2026'), findsOneWidget);
      await tester.tap(find.text('Automatische Sicherungen'));
      await settle(tester);
      await tester.tap(find.textContaining('04.11.2026, 09:00 Uhr'));
      await settle(tester);
      expect(find.text('Sicherung vom 04.11.2026'), findsOneWidget);
      expect(find.textContaining('fehlt: 1 Arbeitszeit.'), findsOneWidget);
    }

    testWidgets('Fehlendes ergänzen', (tester) async {
      await openBackup(tester);
      await tester.tap(find.text('Fehlendes ergänzen'));
      await settle(tester);
      expect(state.data.sessions.map((s) => s.id), ['a', 'b', 'c']);
      expect(find.text('Ergänzt: 1 Arbeitszeit'), findsOneWidget);
      expect(store.files, hasLength(2));
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    });

    testWidgets('Alles ersetzen erst nach Rückfrage', (tester) async {
      await openBackup(tester);
      await tester.tap(find.text('Alles ersetzen'));
      await settle(tester);
      expect(state.data.sessions.map((s) => s.id), ['b', 'c']);
      await tester.tap(find.text('Ersetzen'));
      await settle(tester);
      expect(state.data.sessions.map((s) => s.id), ['a', 'b']);
      // Der vorherige Stand steht zum Zurücknehmen in der Liste.
      final undo = (await backups.list()).firstWhere((e) => e.beforeReplace);
      expect(
          Repository.importJson(await backups.read(undo))
              .sessions
              .map((s) => s.id),
          ['b', 'c']);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    });
  });
}
