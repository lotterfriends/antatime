import 'package:antatime/balance.dart';
import 'package:antatime/labour_law.dart';
import 'package:antatime/models.dart';
import 'package:antatime/reminder.dart';
import 'package:antatime/sync/sync_records.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));
  DateTime t(int day, int h, [int m = 0]) => DateTime(2026, 12, day, h, m);
  Duration hm(int h, [int m = 0]) => Duration(hours: h, minutes: m);
  Duration min(int m) => Duration(minutes: m);

  AppData data(List<WorkSession> sessions,
          {bool law = true, bool deduct = false}) =>
      AppData(
        sessions: sessions,
        absences: [],
        settings: Settings(startDate: DateTime(2026, 1, 1))
          ..labourLaw = law
          ..labourLawDeductBreaks = deduct,
      );

  var n = 0;
  WorkSession w(DateTime start, [DateTime? end]) =>
      WorkSession(id: 'w${n++}', start: start, end: end);

  group('Pflichtpause und Abzug', () {
    test('Pflichtpause nach § 4', () {
      expect(requiredBreak(hm(6)), Duration.zero);
      expect(requiredBreak(hm(6, 1)), min(30));
      expect(requiredBreak(hm(9)), min(30));
      expect(requiredBreak(hm(9, 1)), min(45));
    });

    test('nur so viel abziehen wie nötig', () {
      expect(legalBreakDeduction(hm(6), Duration.zero), Duration.zero);
      expect(legalBreakDeduction(hm(6, 10), Duration.zero), min(10));
      expect(legalBreakDeduction(hm(8), Duration.zero), min(30));
      expect(legalBreakDeduction(hm(8), min(20)), min(10));
      expect(legalBreakDeduction(hm(8), min(30)), Duration.zero);
      // 20 Minuten genügen nicht: Bei 9:00 h sind 30 Minuten nötig.
      expect(legalBreakDeduction(hm(9, 20), Duration.zero), min(30));
      expect(legalBreakDeduction(hm(9, 40), Duration.zero), min(40));
      expect(legalBreakDeduction(hm(10), Duration.zero), min(45));
      expect(legalBreakDeduction(hm(10), min(30)), min(15));
      expect(legalBreakDeduction(hm(9, 10), min(30)), min(10));
    });

    test('grossForNet ist die Umkehrung', () {
      for (final b in [Duration.zero, min(20), min(30), min(45)]) {
        for (var m = 5 * 60; m <= 11 * 60; m += 5) {
          final net = min(m);
          final gross = grossForNet(net, b);
          expect(gross - legalBreakDeduction(gross, b), net,
              reason: 'net $net, Pause $b');
          final before = gross - min(1);
          expect(before - legalBreakDeduction(before, b) < net, isTrue,
              reason: 'net $net, Pause $b');
        }
      }
    });

    test('Pausen unter 15 Minuten zählen nicht', () {
      expect(
          legalBreaksOf([
            w(t(1, 8), t(1, 10)),
            w(t(1, 10, 10), t(1, 12)),
            w(t(1, 12, 20), t(1, 16)),
          ]),
          min(20));
    });
  });

  group('Stundenkonto', () {
    test('ohne Abzug zählt die erfasste Zeit', () {
      final d = data([w(t(1, 8), t(1, 16))]);
      final s = BalanceCalculator(d, t(2, 8)).statsFor(t(1, 0));
      expect(s.worked, hm(8));
      expect(s.breakDeduction, Duration.zero);
    });

    test('mit Abzug fehlt die Pause in der Arbeitszeit', () {
      final d = data([w(t(1, 8), t(1, 16))], deduct: true);
      final s = BalanceCalculator(d, t(2, 8)).statsFor(t(1, 0));
      expect(s.grossWorked, hm(8));
      expect(s.worked, hm(7, 30));
      expect(s.breakDeduction, min(30));
    });

    test('Abzug nur, wenn der Hauptschalter an ist', () {
      final d = data([w(t(1, 8), t(1, 16))], law: false, deduct: true);
      final s = BalanceCalculator(d, t(2, 8)).statsFor(t(1, 0));
      expect(s.worked, hm(8));
    });

    test('Automatische Pause wird nicht doppelt abgezogen', () {
      // Wie nach der automatischen Pause 12:00–12:30.
      final d = data([w(t(1, 7), t(1, 12)), w(t(1, 12, 30), t(1, 16))],
          deduct: true)
        ..settings.autoBreak = true;
      final s = BalanceCalculator(d, t(2, 8)).statsFor(t(1, 0));
      expect(s.worked, hm(8, 30));
      expect(s.breakDeduction, Duration.zero);
    });

    test('anstehende automatische Pause zählt heute schon', () {
      final d = data([w(t(1, 5))], deduct: true)
        ..settings.autoBreak = true;
      // 6:30 h gearbeitet, Pause um 12:00 kommt noch.
      var s = BalanceCalculator(d, t(1, 11, 30)).statsFor(t(1, 0));
      expect(s.breakDeduction, Duration.zero);
      expect(s.worked, hm(6, 30));

      // Automatisch pausiert (Ende genau um 12:00).
      d.sessions.single.end = t(1, 12);
      s = BalanceCalculator(d, t(1, 12, 10)).statsFor(t(1, 0));
      expect(s.breakDeduction, Duration.zero);

      // Ohne automatische Pause würde abgezogen.
      d.settings.autoBreak = false;
      s = BalanceCalculator(d, t(1, 12, 10)).statsFor(t(1, 0));
      expect(s.breakDeduction, min(30));
    });

    test('Abzug gilt nicht rückwirkend für frühere Zeiträume', () {
      final d = data([w(t(1, 8), t(1, 16)), w(t(10, 8), t(10, 16))]);
      d.settings.applyPeriodValues(
          {'labourLawDeductBreaks': true}, from: t(5, 0));
      final calc = BalanceCalculator(d, t(11, 8));
      expect(calc.statsFor(t(1, 0)).worked, hm(8));
      expect(calc.statsFor(t(10, 0)).worked, hm(7, 30));
    });

    test('Zeiträume von vor der Einstellung ziehen nichts ab', () {
      final s = Settings(startDate: DateTime(2026, 1, 1))
        ..labourLaw = true
        ..labourLawDeductBreaks = true
        ..periods = [SettingsPeriod(DateTime(2026, 6, 30), {'weeklyHours': 40})];
      expect(s.forPeriod(0).deductsLegalBreaks, isFalse);
      expect(s.forPeriod(-1).deductsLegalBreaks, isTrue);
    });

    test('Wochen-Erinnerung rechnet die abgezogene Pause ein', () {
      // Mo 7.12.–Do 10.12. je 7:30 h netto (8 h ohne Pause), Fr ab 8:00.
      final d = data([
        for (var day = 7; day <= 10; day++) w(t(day, 8), t(day, 16)),
        w(t(11, 8)),
      ], deduct: true)
        ..settings.weekTargetReminder = true;
      // 40 h − 4 × 7:30 = 10 h netto am Freitag – 10:45 h erfasst
      // (45 min Pause bei mehr als 9 h) → 18:45 Uhr.
      expect(weekTargetReachedAt(d, t(11, 10)), t(11, 18, 45));
    });

    test('Tagesstunden-Erinnerung rechnet die abgezogene Pause ein', () {
      final d = data([w(t(1, 8))], deduct: true)..settings.dailyHours = 8;
      // 8 h netto = 8:30 h erfasst → 16:30 Uhr.
      expect(targetReachedAt(d, t(1, 10)), t(1, 16, 30));
    });
  });

  group('Hinweise', () {
    List<LabourLawCheck> checks(AppData d, DateTime day, DateTime now) =>
        labourLawHints(BalanceCalculator(d, now), day)
            .map((h) => h.check)
            .toList();

    test('ausgeschaltet: keine Hinweise', () {
      final d = data([w(t(1, 6), t(1, 18))], law: false);
      expect(checks(d, t(1, 0), t(2, 8)), isEmpty);
    });

    test('mehr als 10 Stunden', () {
      final d = data([w(t(1, 6), t(1, 12)), w(t(1, 12, 45), t(1, 17))]);
      expect(checks(d, t(1, 0), t(2, 8)), [LabourLawCheck.maxDay]);
      d.settings.labourLawMaxDay = false;
      expect(checks(d, t(1, 0), t(2, 8)), isEmpty);
    });

    test('Ruhezeit unter 11 Stunden', () {
      final d = data([w(t(1, 12), t(1, 22)), w(t(2, 7), t(2, 9))]);
      final hints = labourLawHints(BalanceCalculator(d, t(3, 8)), t(2, 0));
      expect(hints.map((h) => h.check), [LabourLawCheck.rest]);
      expect(hints.single.detail, contains('9:00 h'));
      // Genau 11 Stunden genügen.
      d.sessions.last.start = t(2, 9);
      d.sessions.last.end = t(2, 10);
      expect(checks(d, t(2, 0), t(3, 8)), isEmpty);
    });

    test('Pause am selben Tag ist keine Ruhezeit', () {
      final d = data([w(t(1, 8), t(1, 12)), w(t(1, 13), t(1, 15))]);
      expect(checks(d, t(1, 0), t(2, 8)), isEmpty);
    });

    test('fehlende Pause – mit und ohne Abzug', () {
      final d = data([w(t(1, 8), t(1, 15))]);
      var hints = labourLawHints(BalanceCalculator(d, t(2, 8)), t(1, 0));
      expect(hints.single.check, LabourLawCheck.breaks);
      expect(hints.single.title, 'Pause fehlt');

      d.settings.labourLawDeductBreaks = true;
      hints = labourLawHints(BalanceCalculator(d, t(2, 8)), t(1, 0));
      expect(hints.single.title, '30 min Pause abgezogen');

      // Der Abzug wird auch ohne den Hinweis erklärt.
      d.settings.labourLawBreaks = false;
      expect(checks(d, t(1, 0), t(2, 8)), [LabourLawCheck.breaks]);
      d.settings.labourLawDeductBreaks = false;
      expect(checks(d, t(1, 0), t(2, 8)), isEmpty);
    });

    test('abgezogene Pause wird auch bei ausgeschalteten Hinweisen erklärt',
        () {
      final d = data([w(t(1, 8), t(1, 16)), w(t(10, 8), t(10, 16))]);
      d.settings
        ..labourLawDeductBreaks = true
        ..applyPeriodValues({'labourLaw': false}, from: t(5, 0));
      final calc = BalanceCalculator(d, t(11, 8));
      expect(calc.statsFor(t(1, 0)).breakDeduction, min(30));
      expect(labourLawHints(calc, t(1, 0)).single.title,
          '30 min Pause abgezogen');
      expect(labourLawHints(calc, t(10, 0)), isEmpty);
    });

    test('45 Minuten nach 9 Stunden', () {
      final d = data([w(t(1, 7), t(1, 12)), w(t(1, 12, 30), t(1, 17))]);
      final hints = labourLawHints(BalanceCalculator(d, t(2, 8)), t(1, 0));
      expect(hints.single.detail, contains('45 Minuten'));
      expect(hints.single.detail, contains('genommen: 30 Minuten'));
    });
  });

  test('Einstellungen: speichern und synchronisieren', () {
    final s = Settings();
    expect((s.labourLaw, s.labourLawMaxDay, s.labourLawRest,
        s.labourLawBreaks, s.labourLawDeductBreaks),
        (false, true, true, true, false));
    final j = Settings.fromJson((Settings()
          ..labourLaw = true
          ..labourLawRest = false
          ..labourLawDeductBreaks = true)
        .toJson());
    expect((j.labourLaw, j.labourLawRest, j.labourLawDeductBreaks),
        (true, false, true));
    for (final f in [
      'labourLaw',
      'labourLawMaxDay',
      'labourLawRest',
      'labourLawBreaks',
      'labourLawDeductBreaks',
    ]) {
      expect(syncedSettings, contains(f));
    }
  });
}
