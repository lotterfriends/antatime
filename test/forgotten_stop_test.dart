import 'package:antatime/app_state.dart';
import 'package:antatime/balance.dart';
import 'package:antatime/forgotten_stop.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/widgets/forgotten_stop_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

// Montag
DateTime _at(int h, [int m = 0]) => DateTime(2026, 11, 9, h, m);

WorkSession _s(DateTime start, [DateTime? end]) =>
    WorkSession(id: '${start.millisecondsSinceEpoch}', start: start, end: end);

ForgottenStop? _stop(List<WorkSession> sessions, DateTime now,
        {Settings? settings, DateTime? snoozedUntil}) =>
    forgottenStop(
      BalanceCalculator(
        AppData(
          sessions: sessions,
          absences: [],
          settings: (settings ?? Settings())..startDate = DateTime(2026, 1, 1),
        ),
        now,
      ),
      snoozedUntil: snoozedUntil,
    );

void main() {
  group('forgottenStop', () {
    test('fragt nach 10 Stunden ohne Pausen, Vorschlag: Tagesstunden', () {
      final sessions = [_s(_at(8), _at(12)), _s(_at(12, 30))];
      final stop = _stop(sessions, _at(19))!;
      expect(stop.since, _at(8));
      expect(stop.askAt, _at(18, 30));
      expect(stop.suggestion, _at(16, 30));
      expect(stop.dueAt(_at(18, 29)), isFalse);
      expect(stop.dueAt(_at(18, 30)), isTrue);
    });

    test('auch über Mitternacht und am nächsten Morgen', () {
      final stop = _stop([_s(_at(8, 2))], _at(24 + 7))!;
      expect(stop.askAt, _at(18, 2));
      expect(stop.suggestion, _at(16, 2));
    });

    test('nicht ohne laufende Zeit und nicht ausgeschaltet', () {
      expect(_stop([_s(_at(8), _at(19))], _at(20)), isNull);
      expect(
          _stop([_s(_at(8))], _at(20),
              settings: Settings(forgottenReminder: false)),
          isNull);
    });

    test('Projektwechsel zählt weiter, langer Abstand beginnt neu', () {
      expect(_stop([_s(_at(8), _at(10)), _s(_at(10))], _at(19))!.askAt,
          _at(18));
      final evening = _stop([_s(_at(6), _at(14)), _s(_at(18))], _at(19))!;
      expect(evening.since, _at(18));
      expect(evening.askAt, _at(24 + 4));
    });

    test('kein Vorschlag, wenn die Tagesstunden schon vorher erreicht waren',
        () {
      final stop = _stop([_s(_at(8), _at(16, 30)), _s(_at(19))], _at(22))!;
      expect(stop.askAt, _at(20, 30));
      expect(stop.suggestion, isNull);
    });

    test('nach langem Tag erneut gestartet: nicht sofort fragen', () {
      final stop = _stop([_s(_at(8), _at(18, 30)), _s(_at(20))], _at(20, 1))!;
      expect(stop.askAt, _at(21));
    });

    test('lange Arbeitstage: erst eine Stunde nach den Tagesstunden', () {
      final stop = _stop([_s(_at(7))], _at(19),
          settings: Settings(
              weeklyHours: 40, dailyHours: 10, workdays: {1, 2, 3, 4}))!;
      expect(stop.askAt, _at(18));
      expect(stop.suggestion, _at(17));
    });

    test('Pausenabzug: Vorschlag mit fehlender Pause', () {
      final stop = _stop([_s(_at(8))], _at(19),
          settings: Settings(labourLaw: true, labourLawDeductBreaks: true))!;
      expect(stop.suggestion, _at(16, 30));
    });

    test('freier Tag: übliche Tagesstunden', () {
      final saturday = DateTime(2026, 11, 14, 9);
      final stop =
          _stop([_s(saturday)], saturday.add(const Duration(hours: 11)))!;
      expect(stop.suggestion, DateTime(2026, 11, 14, 17));
    });

    test('„Läuft noch“ verschiebt die Frage', () {
      final stop =
          _stop([_s(_at(8))], _at(19), snoozedUntil: _at(20, 15))!;
      expect(stop.askAt, _at(20, 15));
      expect(_stop([_s(_at(8))], _at(19), snoozedUntil: _at(3))!.askAt,
          _at(18));
    });
  });

  test('Schwellen je Tag für Android', () {
    AppData data({bool on = true}) => AppData(
        sessions: [], absences: [], settings: Settings(forgottenReminder: on));
    final days = forgottenReminderDays(data(), _at(10), days: 2);
    expect(days.keys, [for (var d = 7; d <= 10; d++) DateTime(2026, 11, d)]);
    expect(days.values.toSet(), {const Duration(hours: 10)});
    expect(forgottenReminderDays(data(on: false), _at(10)), isEmpty);
    // Freitag vergessen, Montag noch am Laufen.
    final friday = data()..sessions.add(_s(DateTime(2026, 11, 6, 8)));
    expect(forgottenReminderDays(friday, _at(10)),
        contains(DateTime(2026, 11, 6)));
  });

  test('gewählte Uhrzeit: die erste nach dem Beginn', () {
    expect(firstTimeAfter(_at(8), 17, 0), _at(17));
    expect(firstTimeAfter(_at(20), 1, 30), _at(24 + 1, 30));
  });

  test('Einstellung: standardmäßig an, bleibt gespeichert', () {
    final def = Settings.fromJson(<String, dynamic>{});
    expect(def.forgottenReminder, isTrue);
    expect(def.forgottenReminderMinutes, 600);
    final s = Settings.fromJson(
        Settings(forgottenReminder: false, forgottenReminderMinutes: 720)
            .toJson());
    expect(s.forgottenReminder, isFalse);
    expect(s.forgottenReminderMinutes, 720);
  });

  group('Karte', () {
    late AppState state;
    // Seit gestern 8:00.
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day - 1, 8);

    Future<void> open(WidgetTester tester) async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      await tester.runAsync(() async {
        await initializeDateFormatting('de_DE');
        final repo = Repository();
        await repo.saveSettings(Settings(
            startDate: dayOf(start), workdays: {1, 2, 3, 4, 5, 6, 7},
            weeklyHours: 56)
          ..showNotification = false);
        final data = await repo.load();
        data.sessions.add(WorkSession(id: 'a', start: start));
        await repo.saveSessions(data.sessions);
        state = AppState(repo, await repo.load());
      });
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: ForgottenStopCard())),
      ));
    }

    testWidgets('übernimmt die vorgeschlagene Endzeit', (tester) async {
      await open(tester);
      final half = start.month == 12 && (start.day == 24 || start.day == 31);
      final end = start.add(Duration(hours: half ? 4 : 8));
      expect(find.text('Feierabend vergessen?'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.textContaining('Ende um'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      expect(state.data.sessions.single.end, end);
      expect(find.text('Feierabend vergessen?'), findsNothing);
      // Gestern beendet: Heute kann normal gestartet werden.
      expect(state.stoppedToday, isFalse);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('„Läuft noch“ blendet die Frage aus, die Zeit läuft weiter',
        (tester) async {
      await open(tester);
      await tester.runAsync(() async {
        await tester.tap(find.text('Läuft noch'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      expect(find.text('Feierabend vergessen?'), findsNothing);
      expect(state.isRunning, isTrue);
    });

    testWidgets('andere Zeit am nächsten Tag erst nach Rückfrage',
        (tester) async {
      await open(tester);
      // Beginn gestern 8:00, gewählt wird 0:00 – also heute.
      await tester.tap(find.text('Andere Zeit'));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(TimePickerDialog));
      Navigator.of(context).pop(const TimeOfDay(hour: 0, minute: 0));
      await tester.pumpAndSettle();
      expect(find.text('Ende am nächsten Tag?'), findsOneWidget);
      expect(find.textContaining('16:00 h'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(state.isRunning, isTrue);
    });

    testWidgets('ungültiges Ende ändert nichts', (tester) async {
      await open(tester);
      await tester.runAsync(() async {
        expect(await state.finishAt('a', start), isNotNull);
        expect(
            await state.finishAt(
                'a', DateTime.now().add(const Duration(hours: 1))),
            isNotNull);
        expect(await state.finishAt('b', now), isNotNull);
      });
      expect(state.isRunning, isTrue);
    });
  });
}
