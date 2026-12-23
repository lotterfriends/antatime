import 'package:antatime/app_state.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/screens/settings/settings_pages.dart';
import 'package:antatime/screens/settings_screen.dart';
import 'package:antatime/screens/setup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  final today = dayOf(DateTime.now());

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

  Future<AppState> open(WidgetTester tester, Settings s) async {
    late AppState state;
    await tester.runAsync(() async {
      final repo = Repository();
      await repo.saveSettings(s..showNotification = false);
      state = AppState(repo, await repo.load());
    });
    return state;
  }

  Future<void> pump(WidgetTester tester, AppState state, Widget home,
      {Size size = const Size(420, 900)}) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        locale: const Locale('de'),
        supportedLocales: const [Locale('de')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: home,
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Lässt die Speicher-Futures laufen.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  testWidgets('Sicherung im Google-Konto ist aus, bis man sie einschaltet',
      (tester) async {
    final state = await open(tester, Settings(startDate: today));
    await pump(tester, state, const DataSettingsPage());
    expect(state.cloudBackup, isFalse);
    await tester.tap(find.text('Im Google-Konto sichern'));
    await settle(tester);
    expect(state.cloudBackup, isTrue);
    // Unter diesem Namen liest es DataBackupAgent.kt.
    await tester.runAsync(() async {
      expect(await SharedPreferencesAsync().getString('cloudBackup'), 'on');
    });
  });

  testWidgets('Übersicht: Gruppen und Stand der Unterseiten', (tester) async {
    final state = await open(
        tester,
        Settings(
            startDate: today,
            targetReminder: false,
            federalState: FederalState.sn,
            absenceWorkFactor: 1.5));
    await pump(tester, state, const SettingsScreen());
    expect(find.text('Für alle Geräte'), findsOneWidget);
    expect(find.text('Dieses Gerät'), findsOneWidget);
    expect(find.text('40 h · Mo–Fr'), findsOneWidget);
    expect(find.text('Sachsen'), findsOneWidget);
    expect(find.text('× 1,5 an freien Tagen'), findsOneWidget);
    expect(find.text('Aus'), findsWidgets); // Projekte, Arbeitszeitgesetz

    // Unterseite öffnen und zurück.
    await tester.tap(find.text('Feiertage & Ferien'));
    await tester.pumpAndSettle();
    expect(find.text('Bundesland'), findsOneWidget);
    expect(find.text('Heiligabend'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Für alle Geräte'), findsOneWidget);
  });

  testWidgets('Suche findet Einstellungen und öffnet ihre Seite',
      (tester) async {
    final state =
        await open(tester, Settings(startDate: today, targetReminder: false));
    await pump(tester, state, const SettingsScreen());
    await tester.enterText(find.byType(SearchBar), 'csv');
    await tester.pumpAndSettle();
    expect(find.text('Berichte'), findsOneWidget);
    expect(find.text('Daten & Sicherung'), findsOneWidget);
    expect(find.text('Für alle Geräte'), findsNothing);

    await tester.enterText(find.byType(SearchBar), 'gibt es nicht');
    await tester.pumpAndSettle();
    expect(find.text('Keine passende Einstellung'), findsOneWidget);

    // Mehrere Wörter: alle müssen passen.
    await tester.enterText(find.byType(SearchBar), 'faktor abend');
    await tester.pumpAndSettle();
    expect(find.text('Faktor am Abend'), findsOneWidget);
    await tester.tap(find.text('Faktor am Abend'));
    await tester.pumpAndSettle();
    expect(find.text('Am Abend'), findsOneWidget);
  });

  testWidgets('Breiter Bildschirm: Übersicht und Unterseite nebeneinander',
      (tester) async {
    final state =
        await open(tester, Settings(startDate: today, targetReminder: false));
    await pump(tester, state, const Scaffold(body: SettingsScreen()),
        size: const Size(1200, 900));
    // Vorgewählt: Arbeitszeit.
    expect(find.text('Arbeitszeit ändern'), findsOneWidget);
    await tester.tap(find.text('Arbeitszeitgesetz'));
    await tester.pumpAndSettle();
    expect(find.text('Hinweise nach Arbeitszeitgesetz'), findsOneWidget);
    // Kein neuer Bildschirm: die Übersicht bleibt daneben stehen.
    expect(find.text('Für alle Geräte'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
  });

  testWidgets('Abendzuschlag: Uhrzeit und Faktor in einem Dialog',
      (tester) async {
    final state =
        await open(tester, Settings(startDate: today, targetReminder: false));
    await pump(tester, state, const SettingsScreen());
    await tester.tap(find.text('Zuschläge'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SwitchListTile, 'Am Abend'));
    await tester.pumpAndSettle();
    expect(find.text('Arbeit am Abend'), findsOneWidget);
    expect(find.text('20:00 Uhr'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'abc');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Zahl zwischen 0 und 10, z. B. 1,5'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '2');
    await tester.tap(find.text('OK'));
    await settle(tester);
    expect(state.data.settings.lateWorkMinutes, 20 * 60);
    expect(state.data.settings.lateWorkFactor, 2);
    expect(find.text('Ab 20:00 Uhr × 2'), findsOneWidget);

    // Eingeschaltet: Tipp auf die Zeile öffnet die Details, der Schalter
    // schaltet aus.
    await tester.tap(find.text('Ab 20:00 Uhr × 2'));
    await tester.pumpAndSettle();
    expect(find.text('Arbeit am Abend'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).first);
    await settle(tester);
    expect(state.data.settings.lateWorkMinutes, isNull);
  });

  testWidgets('Arbeitszeitgesetz: Regeln als Chips', (tester) async {
    final state = await open(
        tester,
        Settings(startDate: today, targetReminder: false)
          ..labourLaw = true);
    await pump(tester, state, const SettingsScreen());
    await tester.tap(find.text('Arbeitszeitgesetz'));
    await tester.pumpAndSettle();
    expect(find.byType(FilterChip), findsNWidgets(3));
    final rest = state.data.settings.labourLawRest;
    await tester.tap(find.widgetWithText(FilterChip, '§ 5 Ruhezeit unter 11 h'));
    await settle(tester);
    expect(state.data.settings.labourLawRest, !rest);
  });

  testWidgets('Startwert: Tastatur mit Minus für negative Stunden',
      (tester) async {
    final state =
        await open(tester, Settings(startDate: today, targetReminder: false));
    await pump(tester, state, const SettingsScreen());
    await tester.tap(find.text('Arbeitszeit & Stundenkonto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Startwert'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.keyboardType,
        const TextInputType.numberWithOptions(signed: true, decimal: true));
    await tester.enterText(find.byType(TextField), '-4');
    await tester.tap(find.text('OK'));
    await settle(tester);
    expect(state.data.settings.startBalanceMinutes, -240);
  });

  testWidgets('Suche: Projekte ausgeschaltet – die Seite bietet das '
      'Einschalten an', (tester) async {
    final state =
        await open(tester, Settings(startDate: today, targetReminder: false));
    await pump(tester, state, const SettingsScreen());
    await tester.enterText(find.byType(SearchBar), 'projekte');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auf Projekte buchen'));
    await tester.pumpAndSettle();
    expect(find.text('Projekte sind ausgeschaltet'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Auf Projekte buchen'));
    await settle(tester);
    expect(state.data.settings.projectBooking, isTrue);
    expect(find.text('Projekte sind ausgeschaltet'), findsNothing);
    expect(find.text('Optionen'), findsOneWidget);
  });

  testWidgets('Ersteinrichtung: Arbeitszeit, Bundesland und Stundenkonto',
      (tester) async {
    late AppState state;
    await tester.runAsync(() async {
      final repo = Repository();
      expect(await repo.setupPending(), isTrue);
      state = AppState(repo, await repo.load())..setupPending = true;
    });
    await pump(
        tester,
        state,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => SetupScreen.showIfPending(context),
                child: const Text('Start'),
              ),
            ),
          ),
        ));
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(find.text('Willkommen bei AnTaTime'), findsOneWidget);
    await tester.tap(find.text('Einrichten'));
    await tester.pumpAndSettle();

    // Freitag frei: 40 h auf vier Tage.
    await tester.tap(find.widgetWithText(FilterChip, 'Fr'));
    await tester.pumpAndSettle();
    expect(find.text('10:00 h pro Arbeitstag'), findsOneWidget);
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bundesland'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sachsen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sachsen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    expect(find.text('Ab wann zählt das Stundenkonto?'), findsOneWidget);
    await tester.tap(find.text('Fertig'));
    await settle(tester);
    expect(find.text('Start'), findsOneWidget);

    final s = state.data.settings;
    expect(s.federalState, FederalState.sn);
    expect(s.workdays, {1, 2, 3, 4});
    expect(s.weeklyHours, 40);
    expect(s.dailyHours, 10);
    expect(state.setupPending, isFalse);
    await tester.runAsync(() async {
      expect(await Repository().setupPending(), isFalse);
    });
  });

  test('Ersteinrichtung nur bei einer neuen Installation', () async {
    final repo = Repository();
    await repo.saveSettings(Settings());
    expect(await repo.setupPending(), isFalse);
    // Bleibt so, auch wenn später nichts mehr gespeichert wäre.
    expect(await Repository().setupPending(), isFalse);
  });
}
