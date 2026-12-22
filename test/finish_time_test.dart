import 'package:antatime/app_state.dart';
import 'package:antatime/balance.dart';
import 'package:antatime/finish_time.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/screens/today_screen.dart';
import 'package:antatime/widgets/finish_preview_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Dienstag, 8 Stunden Soll.
DateTime at(int h, [int m = 0]) => DateTime(2026, 12, 15, h, m);

WorkSession work(DateTime start, [DateTime? end]) =>
    WorkSession(id: '${start.hour}:${start.minute}', start: start, end: end);

FinishPreview? preview(
  DateTime now,
  List<WorkSession> sessions, {
  Duration applied = const Duration(hours: 2),
  void Function(Settings s)? configure,
  List<Absence> absences = const [],
}) {
  final settings = Settings(
      startDate: DateTime(2026, 12, 1), weeklyHours: 40, dailyHours: 8)
    ..autoBreak = false;
  configure?.call(settings);
  return finishPreview(
      BalanceCalculator(
          AppData(
              sessions: sessions, absences: [...absences], settings: settings),
          now),
      applied);
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  test('Laufende Arbeitszeit: Guthaben zieht den Feierabend vor', () {
    final p = preview(at(12), [work(at(8))])!;
    expect(p.start, at(8));
    expect(p.at, at(14));
    expect(p.regular, at(16));
    expect(p.running, isTrue);
    expect(p.reached, isFalse);
  });

  test('Pausiert oder nicht gestartet: gerechnet ab jetzt', () {
    final paused = preview(at(12, 30), [work(at(8), at(12))])!;
    expect(paused.at, at(14, 30));
    expect(paused.regular, at(16, 30));
    expect(paused.running, isFalse);

    final idle = preview(at(9), [])!;
    expect(idle.start, at(9));
    expect(idle.at, at(15));
    expect(idle.regular, at(17));
    expect(idle.started, isFalse);
    // Heute nicht mehr zu schaffen.
    expect(preview(at(20), []), isNull);
  });

  test('Guthaben reicht schon: ab sofort, der Rest bleibt', () {
    final p = preview(at(15), [work(at(8))])!;
    expect(p.reached, isTrue);
    expect(p.at, at(15));
    expect(p.regular, at(16));
    expect(p.left, const Duration(hours: 1));
    // Soll erreicht: Die Stunde von heute steckt schon im Guthaben.
    final over = preview(at(17), [work(at(8))])!;
    expect(over.regular, isNull);
    expect(over.left, const Duration(hours: 2));
    // Mehr Guthaben als ein ganzer Tag.
    expect(preview(at(9), [], applied: const Duration(hours: 9))!.left,
        const Duration(hours: 1));
  });

  test('Automatische Pause zählt nur, wenn sie vor dem Feierabend liegt', () {
    void auto(Settings s) => s
      ..autoBreak = true
      ..autoBreakMinutes = 12 * 60
      ..autoBreakLength = 30;
    final p = preview(at(10), [work(at(8))], configure: auto)!;
    expect(p.at, at(14, 30));
    expect(p.regular, at(16, 30));
    final early = preview(at(10), [work(at(8))],
        configure: auto, applied: const Duration(hours: 5))!;
    expect(early.at, at(11));
    expect(early.regular, at(16, 30));
    // Mitten in der Pause geht es an ihrem Ende weiter.
    final during =
        preview(at(12, 10), [work(at(8), at(12))], configure: auto)!;
    expect(during.at, at(14, 30));
    expect(during.regular, at(16, 30));
  });

  test('Pausenabzug: fehlende Pause verschiebt den Feierabend', () {
    void deduct(Settings s) => s
      ..labourLaw = true
      ..labourLawDeductBreaks = true;
    // 6 Stunden gehen ohne Pause, 8 nur mit 30 Minuten.
    final p = preview(at(10), [work(at(8))], configure: deduct)!;
    expect(p.at, at(14));
    expect(p.regular, at(16, 30));
    // Die laufende Pause zählt mit.
    final paused =
        preview(at(12, 30), [work(at(8), at(12))], configure: deduct)!;
    expect(paused.regular, at(16, 30));
  });

  test('Ohne Guthaben und an freien Tagen keine Vorschau', () {
    expect(preview(at(12), [work(at(8))], applied: Duration.zero), isNull);
    for (final type in [AbsenceType.vacation, AbsenceType.overtime]) {
      expect(
          preview(at(12), [
            work(at(8))
          ], absences: [
            Absence(id: 'a', type: type, from: at(0), to: at(0))
          ]),
          isNull);
    }
    final saturday = DateTime(2026, 12, 19, 10);
    expect(preview(saturday, [work(DateTime(2026, 12, 19, 8))]), isNull);
  });

  testWidgets('Anzeige nennt Uhrzeit und Ersparnis', (tester) async {
    Future<void> show(FinishPreview? p) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: FinishPreviewReveal(preview: p))));
      await tester.pumpAndSettle();
    }

    await show(preview(at(12), [work(at(8))]));
    expect(find.text('Feierabend um 14:00 Uhr'), findsOneWidget);
    expect(find.text('2:00 h früher als 16:00 Uhr'), findsOneWidget);
    for (final t in ['08:00', '14:00', '16:00']) {
      expect(find.text(t), findsOneWidget);
    }
    await show(preview(at(15), [work(at(8))]));
    expect(find.text('Feierabend ab sofort möglich'), findsOneWidget);
    expect(find.textContaining('Danach bleiben 1:00 h'), findsOneWidget);
    await show(null);
    expect(find.textContaining('Feierabend'), findsNothing);
  });

  testWidgets('Startseite: Tipp auf das Guthaben zeigt den Feierabend',
      (tester) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    late AppState state;
    await tester.runAsync(() async {
      final repo = Repository();
      await repo.saveSettings(Settings(
          startDate: dayOf(at(0)),
          startBalanceMinutes: 120,
          weeklyHours: 40,
          dailyHours: 8)
        ..autoBreak = false
        ..showNotification = false);
      state = AppState(repo, await repo.load());
    });
    state.data.sessions.add(work(at(8)));
    state.now = at(12);
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state, child: const MaterialApp(home: TodayScreen())));
    await tester.pump();
    expect(find.textContaining('Feierabend um'), findsNothing);
    await tester.ensureVisible(find.text('+2:00'));
    await tester.tap(find.text('+2:00'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Feierabend um 14:00 Uhr'), findsOneWidget);
    await tester.tap(find.text('+0:00'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.textContaining('Feierabend um'), findsNothing);
    state.dispose();
  });
}
