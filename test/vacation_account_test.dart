import 'dart:convert';

import 'package:antatime/app_state.dart';
import 'package:antatime/balance.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/screens/vacation_account_screen.dart';
import 'package:antatime/sync/sync_records.dart';
import 'package:antatime/vacation_account.dart';
import 'package:antatime/vacation_planner.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  Absence vacation(String id, DateTime from, DateTime to) =>
      Absence(id: id, type: AbsenceType.vacation, from: from, to: to);

  // Je eine Woche Urlaub (Mo–Fr) im Februar und August 2026 und im Januar
  // 2027.
  final absences = [
    vacation('feb', DateTime(2026, 2, 2), DateTime(2026, 2, 6)),
    vacation('aug', DateTime(2026, 8, 3), DateTime(2026, 8, 7)),
    vacation('jan', DateTime(2027, 1, 4), DateTime(2027, 1, 8)),
  ];

  BalanceCalculator calc(Settings s, DateTime now) => BalanceCalculator(
      AppData(sessions: [], absences: [...absences], settings: s), now);

  Settings settings() => Settings(startDate: DateTime(2026, 1, 1));

  test('Genommen, geplant und Rest', () {
    final today = DateTime(2026, 6, 15);
    final a = vacationAccount(calc(settings(), today), 2026, today)!;
    expect(a.entitlement, 30);
    expect(a.carryOver, 0);
    expect(a.taken, 5);
    expect(a.planned, 5);
    expect(a.rest, 20);
    expect(vacationAccount(calc(settings(), today), 2025, today), isNull);
  });

  test('Übertrag: Urlaub zu Jahresbeginn verbraucht ihn, der Rest verfällt',
      () {
    final today = DateTime(2027, 2, 15);
    final a = vacationAccount(calc(settings(), today), 2027, today)!;
    expect(a.carryOver, 20);
    expect(a.taken, 5);
    expect(a.forfeited, 15);
    expect(a.expired, isFalse);
    expect(a.expiry, DateTime(2027, 3, 31));
    expect(a.rest, 30);

    final later = DateTime(2027, 4, 1);
    expect(vacationAccount(calc(settings(), later), 2027, later)!.expired,
        isTrue);

    // Ohne Verfall bleibt der ganze Übertrag.
    final keep = settings()..vacationExpiry = '';
    final b = vacationAccount(calc(keep, today), 2027, today)!;
    expect(b.forfeited, 0);
    expect(b.rest, 45);
  });

  test('Übertrag von Hand: im ersten Jahr und als Korrektur', () {
    final today = DateTime(2026, 6, 15);
    final s = settings()..vacationCarryOver = {2026: 4, 2027: -2};
    final a = vacationAccount(calc(s, today), 2026, today)!;
    expect(a.carryOver, 4);
    expect(a.carryOverManual, isTrue);
    // Der Urlaub im Februar verbraucht den Übertrag.
    expect(a.forfeited, 0);
    expect(a.rest, 24);
    final b = vacationAccount(calc(s, today), 2027, today)!;
    expect(b.carryOver, -2);
    expect(b.forfeited, 0);
    expect(b.rest, 30 - 2 - 5);
  });

  test('Anspruch ab einem Jahr', () {
    final s = settings()..setVacationDaysFrom(2027, 24);
    expect(s.vacationDaysIn(2026), 30);
    expect(s.vacationDaysIn(2027), 24);
    expect(s.vacationDaysIn(2030), 24);
    expect(s.vacationEntitlementSince(2028), 2027);
    expect(s.vacationEntitlementSince(2026), isNull);

    s.setVacationDaysFrom(2029, 20);
    s.setVacationDaysFrom(2027, 26);
    expect(
        [for (var y = 2026; y <= 2030; y++) s.vacationDaysIn(y)],
        [30, 26, 26, 20, 20]);

    // Zurück auf den Standard: nichts mehr gespeichert.
    final t = settings()
      ..setVacationDaysFrom(2027, 24)
      ..setVacationDaysFrom(2027, 30);
    expect(t.vacationEntitlement, isEmpty);
  });

  test('Verfallstag', () {
    final s = settings()..vacationExpiry = '02-29';
    expect(s.vacationExpiryIn(2027), DateTime(2027, 2, 28));
    expect(s.vacationExpiryIn(2028), DateTime(2028, 2, 29));
    expect((settings()..vacationExpiry = '').vacationExpiryIn(2027), isNull);
  });

  test('Wird gespeichert und synchronisiert', () {
    final s = settings()
      ..setVacationDaysFrom(2027, 24.5)
      ..vacationCarryOver = {2026: 3}
      ..vacationExpiry = '';
    final copy = Settings.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
    expect(copy.vacationDaysIn(2027), 24.5);
    expect(copy.vacationCarryOver, {2026: 3});
    expect(copy.vacationExpiry, '');
    // Fehlt der Wert (ältere Version), verfällt der Übertrag zum 31.03.
    expect(Settings.fromJson(<String, dynamic>{}).vacationExpiry, '03-31');

    final data = AppData(sessions: [], absences: [], settings: s);
    final records = recordsOf(data);
    expect(records.keys.where((k) => k.startsWith('u:')).toSet(),
        {'u:e2026', 'u:e2027', 'u:c2026'});
    final dst = AppData(sessions: [], absences: [], settings: settings());
    for (final name in records.keys.where(
        (k) => k.startsWith('u:') || k == 'c:vacationExpiry')) {
      applyRecord(dst, name, jsonDecode(records[name]!));
      expect(contentOf(dst, name), records[name], reason: name);
    }
    expect(dst.settings.vacationDaysIn(2027), 24.5);
    expect(dst.settings.vacationCarryOver, {2026: 3});
    expect(dst.settings.vacationExpiry, '');

    // Je Jahr ein Datensatz: Änderungen verschiedener Jahre bleiben beide.
    applyRecord(dst, 'u:c2028', 1.5);
    expect(dst.settings.vacationCarryOver, {2026: 3, 2028: 1.5});
    applyRecord(dst, 'u:c2026', null, deleted: true);
    expect(dst.settings.vacationCarryOver, {2028: 1.5});
    expect(() => applyRecord(dst, 'u:e2030', -1), throwsFormatException);
    expect(() => applyRecord(dst, 'u:e2030', 'viel'), throwsFormatException);
    applyRecord(dst, 'u:x2030', 3); // unbekannt: übergangen
    expect(dst.settings.vacationDaysIn(2030), 24.5);
  });

  test('Planer: verfallender Übertrag nur bis zum Stichtag', () {
    // Ostern 2027 ist am 28.03. – Brückentage davor und danach.
    final s = Settings(
        startDate: DateTime(2026, 1, 1), federalState: FederalState.ni);
    final c = BalanceCalculator(
        AppData(sessions: [], absences: [], settings: s),
        DateTime(2027, 1, 10));
    final expiry = DateTime(2027, 3, 31);
    final plan = suggestVacation(c,
        year: 2027,
        budget: 0,
        after: DateTime(2027, 1, 10),
        earlyBudget: 4,
        earlyUntil: expiry);
    expect(plan.suggestions, isNotEmpty);
    expect(plan.used, lessThanOrEqualTo(4));
    for (final v in plan.suggestions) {
      for (final r in v.ranges) {
        expect(r.to.isAfter(expiry), isFalse, reason: '$r');
      }
    }
    expect(plan.budget, 4);
    // Ohne frühes Budget: nichts.
    expect(
        suggestVacation(c, year: 2027, budget: 0, after: DateTime(2027, 1, 10))
            .suggestions,
        isEmpty);
  });

  group('App', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final name in ['antatime/presence', 'antatime/notification']) {
        messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
          if (call.method == 'takeNativeChanges') return <String, int>{};
          return null;
        });
      }
    });

    testWidgets('Anspruch früherer Versionen wird übernommen',
        (tester) async {
      await tester.runAsync(() async {
        await SharedPreferencesAsync().setInt('vacationDays', 25);
        final repo = Repository();
        final state = AppState(repo, await repo.load());
        await state.loadDeviceSettings();
        expect(state.data.settings.vacationDaysIn(DateTime.now().year), 25);
        expect(await SharedPreferencesAsync().getInt('vacationDays'), isNull);
        final stored = await Repository().load();
        expect(stored.settings.vacationDaysIn(DateTime.now().year), 25);
      });
    });

    testWidgets('Mit Sync wartet die Übernahme auf den ersten Abgleich',
        (tester) async {
      await tester.runAsync(() async {
        await SharedPreferencesAsync().setInt('vacationDays', 25);
        final repo = Repository();
        await repo.saveSyncState('{}');
        final state = AppState(repo, await repo.load());
        await state.loadDeviceSettings();
        expect(state.data.settings.vacationEntitlement, isEmpty);
        expect(await SharedPreferencesAsync().getInt('vacationDays'), 25);
      });
    });

    testWidgets('Urlaubskonto zeigt das Jahr und ändert den Anspruch',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final year = DateTime.now().year;
      late AppState state;
      await tester.runAsync(() async {
        await initializeDateFormatting('de_DE');
        final repo = Repository();
        final data = await repo.load();
        data.settings.startDate = DateTime(year);
        await repo.saveSettings(data.settings);
        state = AppState(repo, await repo.load());
      });
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(
          locale: Locale('de'),
          supportedLocales: [Locale('de')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: VacationAccountScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('$year'), findsOneWidget);
      expect(find.text('30 Tage'), findsNWidgets(2)); // Anspruch und Rest

      await tester.tap(find.text('Anspruch'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '27,5');
      await tester.tap(find.text('OK'));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(state.data.settings.vacationDaysIn(year), 27.5);
      expect(find.text('27,5 Tage'), findsNWidgets(2));

      // Ungültig: halbe Tage höchstens.
      await tester.tap(find.text('Anspruch'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '2,3');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ganze oder halbe Tage'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();

      // Nächstes Jahr: Übertrag aus diesem.
      await tester.tap(find.byTooltip('Nächstes Jahr'));
      await tester.pumpAndSettle();
      expect(find.text('Übertrag aus $year'), findsOneWidget);
      expect(find.text('Genommen'), findsNothing);
      expect(find.text('Geplant'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
