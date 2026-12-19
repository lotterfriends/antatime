import 'package:antatime/app_state.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  final today = dayOf(DateTime.now());
  DateTime days(int n) => DateTime(today.year, today.month, today.day + n);

  Map<String, dynamic> model(double weekly, Set<int> wd) =>
      (Settings(weeklyHours: weekly, dailyHours: weekly / wd.length)
            ..workdays = wd)
          .workTimeValues();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    PackageInfo.setMockInitialValues(
        appName: 'AnTaTime',
        packageName: 'antatime',
        version: '1.0.0',
        buildNumber: '1',
        buildSignature: '');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['antatime/presence', 'antatime/notification']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (call.method == 'takeNativeChanges') return <String, int>{};
        return null;
      });
    }
  });

  /// AppState mit den Einstellungen [s].
  Future<AppState> open(WidgetTester tester, Settings s) async {
    late AppState state;
    await tester.runAsync(() async {
      final repo = Repository();
      await repo.saveSettings(s..showNotification = false);
      state = AppState(repo, await repo.load());
    });
    return state;
  }

  testWidgets('Rückwirkend: nur so weit, wie der bisherige Wert galt',
      (tester) async {
    // Bis vor 60 Tagen Sachsen, seitdem Bayern.
    final s = Settings(startDate: days(-400), federalState: FederalState.by,
        targetReminder: false);
    s.periods = [
      SettingsPeriod(days(-61),
          {...s.periodValues(), 'federalState': FederalState.sn.name}),
    ];
    final state = await open(tester, s);
    await tester.runAsync(() async {
      expect(
          await state.updateSettings((x) => x.federalState = FederalState.be),
          isTrue);
      expect(state.calc.settingsFor(days(-1)).federalState, FederalState.by);
      expect(state.calc.settingsFor(today).federalState, FederalState.be);
      await state.applySettingsRetroactively();
    });
    final calc = state.calc;
    expect(calc.settingsFor(days(-100)).federalState, FederalState.sn);
    expect(calc.settingsFor(days(-60)).federalState, FederalState.be);
    expect(calc.settingsFor(days(-1)).federalState, FederalState.be);
  });

  testWidgets('Pausenabzug rückwirkend, obwohl der Hauptschalter erst ab '
      'heute an ist', (tester) async {
    final s = Settings(startDate: days(-30), targetReminder: false);
    final state = await open(tester, s);
    await tester.runAsync(() async {
      // Hauptschalter: ändert am Konto nichts, also ohne Nachfrage.
      expect(await state.updateSettings((x) => x.labourLaw = true), isFalse);
      expect(state.calc.settingsFor(days(-1)).labourLaw, isFalse);
      expect(
          await state.updateSettings((x) => x.labourLawDeductBreaks = true),
          isTrue);
      expect(state.calc.settingsFor(days(-1)).deductsLegalBreaks, isFalse);
      await state.applySettingsRetroactively();
    });
    expect(state.calc.settingsFor(days(-10)).deductsLegalBreaks, isTrue);
    expect(state.calc.settingsFor(today).deductsLegalBreaks, isTrue);
  });

  testWidgets('Erfassungsbeginn heute: Änderung gilt auch vor einem '
      'geplanten Modell', (tester) async {
    final s = Settings(startDate: today, targetReminder: false)
      ..putWorkTimeModel(days(60), model(30, {1, 2, 3, 4}));
    final state = await open(tester, s);
    await tester.runAsync(() async {
      expect(
          await state.updateSettings((x) => x.federalState = FederalState.by),
          isFalse);
    });
    expect(state.calc.settingsFor(today).federalState, FederalState.by);
    expect(state.calc.settingsFor(days(90)).federalState, FederalState.by);
    expect(state.data.settings.workTimeModels(), hasLength(2));
  });

  testWidgets('Modell verschieben und löschen', (tester) async {
    final s = Settings(startDate: days(-400), targetReminder: false)
      ..putWorkTimeModel(days(-30), model(30, {1, 2, 3, 4}));
    final state = await open(tester, s);
    final moved = state.data.settings.workTimeModels()[1];
    await tester.runAsync(() => state.saveWorkTimeModel(
        days(-10), model(30, {1, 2, 3, 4}),
        old: moved));
    var models = state.data.settings.workTimeModels();
    expect(models.map((m) => m.from), [null, days(-10)]);
    expect(state.calc.targetFor(days(-20)),
        state.calc.settingsFor(days(-20)).workdays.contains(days(-20).weekday)
            ? const Duration(hours: 8)
            : Duration.zero);

    await tester.runAsync(() => state.deleteWorkTimeModel(days(-10)));
    models = state.data.settings.workTimeModels();
    expect(models, hasLength(1));
    // Gespeichert.
    await tester.runAsync(() async {
      final stored = await Repository().load();
      expect(stored.settings.workTimeModels(), hasLength(1));
    });
  });

  testWidgets('Einstellungen: Arbeitszeit ab einem Tag ändern',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final s = Settings(startDate: days(-400), targetReminder: false);
    final state = await open(tester, s);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const MaterialApp(
        locale: Locale('de'),
        supportedLocales: [Locale('de')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: SettingsScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    // Die Übersicht zeigt das aktuelle Modell, die Unterseite die Details.
    expect(find.text('40 h · Mo–Fr'), findsOneWidget);
    await tester.tap(find.text('Arbeitszeit & Stundenkonto'));
    await tester.pumpAndSettle();
    expect(find.text('40 h · Mo–Fr'), findsOneWidget);
    expect(find.text('aktuell'), findsOneWidget);

    await tester.tap(find.text('Arbeitszeit ändern'));
    await tester.pumpAndSettle();
    expect(find.text('Gültig ab'), findsOneWidget);
    // Freitag abwählen: Tagesstunden bleiben, die Woche hat 32 h.
    await tester.tap(find.widgetWithText(FilterChip, 'Fr').last);
    await tester.pumpAndSettle();
    expect(find.text('32 h'), findsOneWidget);
    await tester.tap(find.text('Speichern'));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    // Ab heute neu, bis gestern das bisherige Modell.
    expect(find.text('32 h · Mo–Do'), findsOneWidget);
    expect(find.text('40 h · Mo–Fr'), findsOneWidget);
    final models = state.data.settings.workTimeModels();
    expect(models.map((m) => m.from), [null, today]);
  });
}
