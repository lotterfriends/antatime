import 'dart:convert';

import 'package:antatime/balance.dart';
import 'package:antatime/format.dart';
import 'package:antatime/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // „Heute“ ist Mo 14.12.2026.
  final now = DateTime(2026, 12, 14, 12);

  Map<String, dynamic> model(double weekly, Set<int> days) =>
      (Settings(weeklyHours: weekly, dailyHours: weekly / days.length)
            ..workdays = days)
          .workTimeValues();

  Settings fullTime() => Settings(startDate: DateTime(2026, 1, 1));

  BalanceCalculator calc(Settings s) =>
      BalanceCalculator(AppData(sessions: [], absences: [], settings: s), now);

  List<String> summary(Settings s) => [
        for (final m in s.workTimeModels())
          '${m.from == null ? 'Beginn' : dayKey(m.from!)}–'
              '${m.until == null ? '' : dayKey(m.until!)}: '
              '${formatHoursNumber(m.settings.weeklyTargetMinutes / 60)} '
              '${formatWorkdaySet(m.settings.workdays)}',
      ];

  test('Teilzeit ab 01.03.: das Konto davor bleibt bei 40 h', () {
    final s = fullTime()
      ..putWorkTimeModel(DateTime(2026, 3, 1), model(30, {1, 2, 3, 4}));
    expect(summary(s), [
      'Beginn–2026-02-28: 40 Mo–Fr',
      '2026-03-01–: 30 Mo–Do',
    ]);
    final c = calc(s);
    // Fr 27.02. noch Arbeitstag mit 8 h, Fr 06.03. frei, Do 05.03. 7:30 h.
    expect(c.targetFor(DateTime(2026, 2, 27)), const Duration(hours: 8));
    expect(c.targetFor(DateTime(2026, 3, 6)), Duration.zero);
    expect(c.targetFor(DateTime(2026, 3, 5)),
        const Duration(hours: 7, minutes: 30));
  });

  test('Ein Modell dazwischen gilt bis zum nächsten', () {
    final s = fullTime()
      ..putWorkTimeModel(DateTime(2026, 6, 1), model(20, {1, 2}))
      ..putWorkTimeModel(DateTime(2026, 4, 1), model(35, {1, 2, 3, 4, 5}));
    expect(summary(s), [
      'Beginn–2026-03-31: 40 Mo–Fr',
      '2026-04-01–2026-05-31: 35 Mo–Fr',
      '2026-06-01–: 20 Mo, Di',
    ]);

    // Am selben Tag erneut: ersetzt das Modell.
    s.putWorkTimeModel(DateTime(2026, 4, 1), model(30, {1, 2, 3, 4}));
    expect(summary(s)[1], '2026-04-01–2026-05-31: 30 Mo–Do');

    // Gelöscht: Dort gilt wieder das vorige Modell.
    s.removeWorkTimeModel(DateTime(2026, 4, 1));
    expect(summary(s), [
      'Beginn–2026-05-31: 40 Mo–Fr',
      '2026-06-01–: 20 Mo, Di',
    ]);
    expect(s.periods, hasLength(1));

    // Das erste Modell lässt sich nicht löschen.
    s.removeWorkTimeModel(DateTime(2026, 1, 1));
    expect(summary(s), hasLength(2));
  });

  test('Ab Erfassungsbeginn: gilt rückwirkend bis zum nächsten Modell', () {
    final s = fullTime()
      ..putWorkTimeModel(DateTime(2026, 9, 1), model(20, {1, 2}))
      ..putWorkTimeModel(DateTime(2025, 6, 1), model(38.5, {1, 2, 3, 4, 5}));
    expect(summary(s), [
      'Beginn–2026-08-31: 38,5 Mo–Fr',
      '2026-09-01–: 20 Mo, Di',
    ]);
  });

  test('Künftiges Modell: heute gilt noch das bisherige', () {
    final s = fullTime()
      ..putWorkTimeModel(DateTime(2027, 3, 1), model(30, {1, 2, 3, 4}));
    final c = calc(s);
    expect(c.targetFor(DateTime(2026, 12, 18)), const Duration(hours: 8));
    expect(c.targetFor(DateTime(2027, 3, 5)), Duration.zero);
    expect(s.workTimeModels().first.covers(now), isTrue);
  });

  test('Andere Einstellungen ab heute behalten künftige Modelle', () {
    final s = fullTime()
      ..putWorkTimeModel(DateTime(2027, 3, 1), model(30, {1, 2, 3, 4}));
    s.applyPeriodValues({'federalState': FederalState.by.name},
        from: DateTime(2026, 12, 14));
    expect(summary(s), [
      'Beginn–2027-02-28: 40 Mo–Fr',
      '2027-03-01–: 30 Mo–Do',
    ]);
    expect(s.federalState, FederalState.by);
    final c = calc(s);
    expect(c.settingsFor(DateTime(2026, 12, 13)).federalState, isNull);
    expect(c.settingsFor(DateTime(2026, 12, 14)).federalState,
        FederalState.by);
    expect(c.settingsFor(DateTime(2027, 6, 1)).federalState, FederalState.by);
  });

  test('Bundesland-Wechsel trennt keine Arbeitszeitmodelle', () {
    final s = fullTime()
      ..applyPeriodValues({'federalState': FederalState.sn.name},
          from: DateTime(2026, 7, 1));
    expect(s.periods, hasLength(1));
    expect(summary(s), ['Beginn–: 40 Mo–Fr']);
  });

  test('Modelle werden gespeichert und wieder gelesen', () {
    final s = fullTime()
      ..putWorkTimeModel(DateTime(2026, 3, 1), model(30, {1, 2, 3, 4}));
    final copy = Settings.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
    expect(summary(copy), summary(s));
  });

  test('Arbeitstage in Kurzform', () {
    expect(formatWorkdaySet({1, 2, 3, 4, 5}), 'Mo–Fr');
    expect(formatWorkdaySet({1, 2, 3, 4}), 'Mo–Do');
    expect(formatWorkdaySet({1, 3, 5}), 'Mo, Mi, Fr');
    expect(formatWorkdaySet({1, 2, 3, 5}), 'Mo–Mi, Fr');
    expect(formatWorkdaySet({6, 7}), 'Sa, So');
    expect(formatWorkdaySet({}), 'keine Arbeitstage');
  });

  test('Modelle vor dem Erfassungsbeginn fehlen; das erste gilt seit Beginn',
      () {
    final s = fullTime()
      ..putWorkTimeModel(DateTime(2026, 3, 1), model(30, {1, 2, 3, 4}))
      ..startDate = DateTime(2026, 5, 1);
    expect(summary(s), ['Beginn–: 30 Mo–Do']);
    // Bearbeiten ändert es wirklich.
    s.putWorkTimeModel(null, model(20, {1, 2}));
    expect(summary(s), ['Beginn–: 20 Mo, Di']);
  });

  test('Je Tag festgelegt und sonst gleich: eigene Modelle', () {
    final manual = (Settings(weeklyHours: 40, manualDailyHours: true)
          ..dailyMinutes = {1: 480, 2: 480, 3: 480, 4: 480, 5: 480})
        .workTimeValues();
    final s = fullTime()..putWorkTimeModel(DateTime(2026, 6, 1), manual);
    expect(s.workTimeModels(), hasLength(2));
    // Ohne Tagesstunden je Tag zählen abweichende Wochenstunden nicht.
    final t = fullTime()
      ..applyPeriodValues({'weeklyHours': 38.0}, from: DateTime(2026, 6, 1));
    expect(t.workTimeModels(), hasLength(1));
  });

  test('Seit wann ein Wert gilt', () {
    final s = fullTime()
      ..applyPeriodValues({'federalState': FederalState.sn.name},
          from: DateTime(2026, 3, 1))
      ..putWorkTimeModel(DateTime(2026, 6, 1), model(30, {1, 2, 3, 4}));
    expect(s.sameValuesSince(DateTime(2026, 9, 1),
        {'federalState': FederalState.sn.name}), DateTime(2026, 3, 1));
    expect(s.sameValuesSince(DateTime(2026, 9, 1), {'christmasEve': 'half'}),
        isNull);
  });
}
