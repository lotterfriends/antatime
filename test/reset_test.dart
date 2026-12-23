import 'dart:async';

import 'package:antatime/app_state.dart';
import 'package:antatime/backup/auto_backup.dart';
import 'package:antatime/models.dart';
import 'package:antatime/presence.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/sync/sync_service.dart';
import 'package:antatime/widgets/reset_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'memory_backup_store.dart';

/// Eingerichteter Sync ohne Server: merkt sich, wie er beendet wurde.
class _FakeSync extends SyncService {
  _FakeSync(super.store, {this.online = true, this.gate});

  /// Hält das Beenden an, bis er erfüllt ist (langsamer Server).
  final Completer<void>? gate;

  /// Ist der Server erreichbar (nötig, um dort zu löschen)?
  final bool online;
  bool _enabled = true;

  /// Mit welchem `deleteRemote` der Sync beendet wurde.
  final disabled = <bool>[];

  @override
  bool get enabled => _enabled;

  @override
  Future<bool> disable({bool deleteRemote = false}) async {
    await gate?.future;
    if (deleteRemote && !online) return false;
    disabled.add(deleteRemote);
    _enabled = false;
    return true;
  }

  @override
  void localChanged() {}
}

void main() {
  late AppState state;
  late Repository repo;
  late MemoryBackupStore backups;

  setUpAll(() => initializeDateFormatting('de_DE'));

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    // Tests laufen als Android: Die native Seite nimmt alles hin.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('antatime/presence'), (call) async => null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('antatime/notification'),
        (call) async {
      switch (call.method) {
        // Wie TrackingStore.kt: Die Arbeitszeiten schreibt die native Seite.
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

  Future<void> open(WidgetTester tester,
      {bool? syncOnline, bool subPage = false, Completer<void>? gate}) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    await tester.runAsync(() async {
      repo = Repository();
      final data = await repo.load();
      backups = MemoryBackupStore();
      state = AppState(repo, data,
          backups: AutoBackup(backups),
          sync: syncOnline == null ? null : _FakeSync(repo, online: syncOnline, gate: gate));
      // Etwas zum Löschen: eine Arbeitszeit, geänderte Einstellungen und
      // Einstellungen, die nur für dieses Gerät gelten.
      await state.toggle();
      await state.toggle();
      await state.updateSettings((s) => s.weeklyHours = 30);
      await state.backupIfDue();
      await state.setThemeMode(ThemeMode.dark);
      await state.setCloudBackup(true);
      await state.setPresence(PresenceConfig(ssid: 'Büro'));
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        home: subPage
            ? Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) => const Scaffold(body: ResetTile()))),
                  child: const Text('Unterseite öffnen'),
                ),
              )
            : const Scaffold(body: ResetTile()),
      ),
    ));
    await tester.pumpAndSettle();
    if (subPage) {
      await tester.tap(find.text('Unterseite öffnen'));
      await tester.pumpAndSettle();
    }
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.text('Alles löschen'));
    // Mehrere Runden: Die Schritte wechseln zwischen echter und Testzeit.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      // Nicht pumpAndSettle: Solange gelöscht wird, dreht sich die Anzeige.
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  void expectKept() {
    expect(state.data.sessions, hasLength(1));
    expect(state.data.settings.weeklyHours, 30);
    expect(state.themeMode, ThemeMode.dark);
    expect(state.presence.ssid, 'Büro');
    expect(state.cloudBackup, isTrue);
    expect(backups.files, hasLength(1));
    expect(state.setupPending, isFalse);
    expect(find.text('Willkommen bei AnTaTime'), findsNothing);
  }

  Future<void> expectReset(WidgetTester tester) async {
    expect(state.data.sessions, isEmpty);
    expect(state.data.settings.weeklyHours, isNot(30));
    expect(state.themeMode, ThemeMode.system);
    expect(state.presence.isEmpty, isTrue);
    expect(state.cloudBackup, isFalse);
    expect(backups.files, isEmpty);
    // Die Ersteinrichtung ist offen – und käme auch nach einem Neustart.
    expect(find.text('Willkommen bei AnTaTime'), findsOneWidget);
    // Auch gespeichert ist nichts mehr.
    await tester.runAsync(() async {
      final stored = await Repository().load();
      expect(stored.sessions, isEmpty);
      expect(stored.settings.weeklyHours, isNot(30));
      expect((await Repository().loadPresence()).isEmpty, isTrue);
      expect(await Repository().loadCloudBackup(), isFalse);
      expect(await Repository().setupPending(), isTrue);
    });
  }

  testWidgets('rot markiert; ohne Bestätigung wird nichts gelöscht',
      (tester) async {
    await open(tester);
    final title = tester.widget<Text>(find.text('App zurücksetzen'));
    final error = Theme.of(tester.element(find.byType(ResetTile)))
        .colorScheme
        .error;
    expect(title.style?.color, error);
    expect(tester.widget<Icon>(find.byIcon(Icons.delete_forever_outlined)).color,
        error);

    await tester.tap(find.text('App zurücksetzen'));
    await tester.pumpAndSettle();
    expect(find.text('App zurücksetzen?'), findsOneWidget);
    expect(find.textContaining('1 Arbeitszeit, 0 Abwesenheiten'), findsOneWidget);
    expect(find.textContaining('unwiderruflich'), findsOneWidget);
    expect(find.textContaining('automatischen Sicherungen'), findsOneWidget);
    // Ohne Sync keine Frage nach dem Server.
    expect(find.byType(CheckboxListTile), findsNothing);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expectKept();
  });

  testWidgets('nach Bestätigung ist alles weg', (tester) async {
    await open(tester);
    await tester.tap(find.text('App zurücksetzen'));
    await tester.pumpAndSettle();
    await confirm(tester);
    await expectReset(tester);
  });

  testWidgets('Ersteinrichtung überspringen führt zur ersten Seite zurück',
      (tester) async {
    await open(tester, subPage: true);
    await tester.tap(find.text('App zurücksetzen'));
    await tester.pumpAndSettle();
    await confirm(tester);
    await expectReset(tester);
    await tester.tap(find.text('Überspringen'));
    await tester.pumpAndSettle();
    expect(find.text('Unterseite öffnen'), findsOneWidget);
    expect(state.setupPending, isFalse);
    await tester.runAsync(() async {
      expect(await Repository().setupPending(), isFalse);
    });
  });

  testWidgets('mit Sync: beendet ihn hier, Server bleibt unberührt',
      (tester) async {
    await open(tester, syncOnline: true);
    await tester.tap(find.text('App zurücksetzen'));
    await tester.pumpAndSettle();
    expect(find.text('Auch die Daten auf dem Server löschen'), findsOneWidget);
    expect(find.textContaining('bleiben erhalten'), findsOneWidget);
    await confirm(tester);
    expect((state.sync as _FakeSync).disabled, [false]);
    await expectReset(tester);
  });

  testWidgets('mit Sync: auf Wunsch auch auf dem Server löschen',
      (tester) async {
    await open(tester, syncOnline: true);
    await tester.tap(find.text('App zurücksetzen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    expect(find.textContaining('endet auf allen Geräten'), findsOneWidget);
    await confirm(tester);
    expect((state.sync as _FakeSync).disabled, [true]);
    await expectReset(tester);
  });

  testWidgets('während des Löschens gesperrt: kein zweites Zurücksetzen',
      (tester) async {
    final gate = Completer<void>();
    await open(tester, syncOnline: true, gate: gate);
    await tester.tap(find.text('App zurücksetzen'));
    await tester.pumpAndSettle();
    await confirm(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('App zurücksetzen'), warnIfMissed: false);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('App zurücksetzen?'), findsNothing);
    // Auch „Zurück“ schließt die Anzeige nicht.
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    gate.complete();
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await expectReset(tester);
  });

  test('Einrichtung entfällt, wenn schon weitergearbeitet wurde', () async {
    final repo = Repository();
    await repo.clear();
    // Standardwerte allein sind keine Nutzung.
    final data = await repo.load();
    expect(await repo.setupPending(), isTrue);
    // Ein anderer Tab stellt etwas ein, ohne die Einrichtung zu sehen.
    await repo.saveSettings(data.settings..weeklyHours = 30);
    expect(await repo.setupPending(), isFalse);

    await repo.clear();
    await repo.load();
    await repo.saveSessions([WorkSession(id: 'a', start: DateTime(2026, 12, 1, 8))]);
    expect(await repo.setupPending(), isFalse);
  });

  testWidgets('Server nicht erreichbar: nichts wird gelöscht', (tester) async {
    await open(tester, syncOnline: false);
    await tester.tap(find.text('App zurücksetzen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await confirm(tester);
    expect((state.sync as _FakeSync).disabled, isEmpty);
    expect(state.sync.enabled, isTrue);
    expectKept();
    expect(find.text('Keine Verbindung zum Server – nichts gelöscht.'),
        findsOneWidget);
  });
}
