import 'package:antatime/balance.dart';
import 'package:antatime/models.dart';
import 'package:antatime/vacation_planner.dart';
import 'package:flutter_test/flutter_test.dart';

BalanceCalculator _calc({
  FederalState? state = FederalState.ni,
  FederalState? school,
  List<Absence>? absences,
  List<Absence>? closures,
}) =>
    BalanceCalculator(
      AppData(
        sessions: [],
        absences: absences ?? [],
        closures: closures,
        settings: Settings(
          startDate: DateTime(2026, 1, 1),
          federalState: state,
          schoolHolidayState: school,
        ),
      ),
      DateTime(2026, 12, 6, 8),
    );

Absence _absence(AbsenceType type, DateTime from, DateTime to) =>
    Absence(id: '${type.name}-${from.day}', type: type, from: from, to: to);

void main() {
  test('Ein Urlaubstag: Brückentag nach Christi Himmelfahrt', () {
    // Christi Himmelfahrt 2027: Donnerstag, 6. Mai.
    final plan = suggestVacation(_calc(), year: 2027, budget: 1);
    final s = plan.suggestions.single;
    expect(s.ranges.single, (from: DateTime(2027, 5, 7), to: DateTime(2027, 5, 7)));
    expect(s.from, DateTime(2027, 5, 6));
    expect(s.to, DateTime(2027, 5, 9));
    expect(s.vacationDays, 1);
    expect(s.freeDays, 4);
    expect(s.reasons, contains('Christi Himmelfahrt'));
    expect(plan.used, 1);
    expect(plan.unused, 0);
  });

  test('Feiertag am Wochenende macht die Woche davor nicht zur Brücke', () {
    // Tag der Arbeit 2027 ist ein Samstag.
    final plan = suggestVacation(_calc(), year: 2027, budget: 30);
    for (final s in plan.suggestions) {
      for (final r in s.ranges) {
        expect(r.from, isNot(DateTime(2027, 4, 26)));
      }
    }
  });

  test('Brückentag steht für sich, die Verlängerung einzeln dahinter', () {
    final plan = suggestVacation(_calc(), year: 2027, budget: 30);
    final i = plan.suggestions.indexWhere(
        (s) => s.ranges.first.from == DateTime(2027, 5, 7));
    final bridge = plan.suggestions[i], more = plan.suggestions[i + 1];
    expect(bridge.extension, isFalse);
    expect(bridge.vacationDays, 1);
    expect(bridge.freeDays, 4);
    // Montag bis Mittwoch davor: zusammen 1. bis 9. Mai.
    expect(more.extension, isTrue);
    expect(more.ranges.single,
        (from: DateTime(2027, 5, 3), to: DateTime(2027, 5, 5)));
    expect(more.vacationDays, 3);
    expect(more.from, DateTime(2027, 5, 1));
    expect(more.to, DateTime(2027, 5, 9));
    expect(more.freeDays, 9);
    // Kein Tag wird zweimal vorgeschlagen.
    final seen = <DateTime>{};
    for (final s in plan.suggestions) {
      for (final r in s.ranges) {
        for (var d = r.from;
            !d.isAfter(r.to);
            d = DateTime(d.year, d.month, d.day + 1)) {
          expect(seen.add(d), isTrue, reason: '$d');
        }
      }
    }
  });

  test('Budget wird nie überschritten, kein Urlaub länger als erlaubt', () {
    for (final budget in [0.0, 0.5, 3.0, 12.0, 30.0]) {
      for (final maxBlock in [5.0, 10.0]) {
        final plan = suggestVacation(_calc(school: FederalState.ni),
            year: 2027, budget: budget, maxBlock: maxBlock);
        expect(plan.used, lessThanOrEqualTo(budget));
        for (final s in plan.suggestions) {
          expect(s.vacationDays, lessThanOrEqualTo(maxBlock));
          expect(s.vacationDays, greaterThan(0));
          expect(s.freeDays, greaterThan(s.vacationDays));
        }
        expect(plan.freeDays, greaterThanOrEqualTo(plan.used));
      }
    }
    expect(suggestVacation(_calc(), year: 2027, budget: 0).suggestions, isEmpty);
  });

  test('Vorgeschlagene Tage sind Arbeitstage ohne Feiertag, die Summe stimmt',
      () {
    final calc = _calc(school: FederalState.ni);
    final plan = suggestVacation(calc, year: 2027, budget: 30);
    for (final s in plan.suggestions) {
      var sum = 0.0;
      for (final r in s.ranges) {
        // Urlaub beginnt und endet an einem Arbeitstag.
        for (final d in [r.from, r.to]) {
          expect(d.weekday, lessThan(6));
          expect(calc.holidayFor(d), isNull);
        }
        sum += calc.workdaysOf(
            Absence(id: 'x', type: AbsenceType.vacation, from: r.from, to: r.to));
      }
      expect(sum, s.vacationDays);
    }
  });

  test('Heiligabend und Silvester kosten einen halben Tag', () {
    final plan = suggestVacation(_calc(), year: 2027, budget: 30);
    // 20.–23. und 27.–30. Dezember 2027 ganz, 24. und 31. je zur Hälfte.
    final xmas = plan.suggestions
        .where((s) => s.ranges.first.from.month == 12)
        .toList();
    expect(xmas.map((s) => s.vacationDays), [4.5, 4.5]);
    expect(xmas.map((s) => s.extension), [false, true]);
    expect(xmas.last.from, DateTime(2027, 12, 18));
    expect(xmas.last.to, DateTime(2028, 1, 2));
    expect(xmas.last.freeDays, 16);
  });

  test('Vergangene Tage und andere Jahre bleiben außen vor', () {
    final plan = suggestVacation(_calc(),
        year: 2027, budget: 30, after: DateTime(2027, 6, 30));
    expect(plan.suggestions, isNotEmpty);
    for (final s in plan.suggestions) {
      for (final r in s.ranges) {
        expect(r.from.isAfter(DateTime(2027, 6, 30)), isTrue);
        expect(r.to.year, 2027);
      }
    }
  });

  test('Vorhandene Abwesenheiten werden nicht überschrieben', () {
    // Schon Urlaub am Brückentag nach Himmelfahrt.
    final taken = _absence(
        AbsenceType.vacation, DateTime(2027, 5, 7), DateTime(2027, 5, 7));
    final calc = _calc(absences: [taken]);
    expect(plannedVacationDays(calc, 2027), 1);
    final plan = suggestVacation(calc, year: 2027, budget: 30);
    for (final s in plan.suggestions) {
      for (final r in s.ranges) {
        expect(overlappingAbsences(calc.data.absences,
            Absence(id: 'x', type: AbsenceType.vacation, from: r.from, to: r.to)),
            isEmpty);
      }
    }
  });

  test('Krankheit zählt nicht als frei und bleibt unberührt', () {
    // Krank am Dienstag nach Ostern 2027 (Ostermontag: 29. März).
    final sick = _absence(
        AbsenceType.sick, DateTime(2027, 3, 30), DateTime(2027, 3, 30));
    final plan =
        suggestVacation(_calc(absences: [sick]), year: 2027, budget: 30);
    // Mittwoch bis Freitag schließen nicht mehr an Ostern an: kein Vorschlag.
    for (final s in plan.suggestions) {
      for (final r in s.ranges) {
        expect(r.to.isBefore(DateTime(2027, 3, 30)) ||
            r.from.isAfter(DateTime(2027, 4, 2)), isTrue);
      }
    }
    // Die Woche vor Ostern endet am Ostermontag, nicht hinter der Krankheit.
    final easter = plan.suggestions
        .where((s) => s.ranges.first.from == DateTime(2027, 3, 22))
        .single;
    expect(easter.to, DateTime(2027, 3, 29));
    expect(easter.freeDays, 10);
  });

  test('Höchstens am Stück zählt schon eingetragenen Urlaub mit', () {
    // Urlaub in der Woche nach Ostern 2027 (30. März bis 2. April, 4 Tage).
    final booked = _absence(
        AbsenceType.vacation, DateTime(2027, 3, 30), DateTime(2027, 4, 2));
    bool beforeEaster(VacationPlan p) => p.suggestions
        .any((s) => s.ranges.first.from == DateTime(2027, 3, 22));
    // 4 neue + 4 vorhandene Urlaubstage: mit Grenze 5 zu viel, mit 10 nicht.
    expect(
        beforeEaster(suggestVacation(_calc(absences: [booked]),
            year: 2027, budget: 30, maxBlock: 5)),
        isFalse);
    final plan = suggestVacation(_calc(absences: [booked]),
        year: 2027, budget: 30, maxBlock: 10);
    expect(beforeEaster(plan), isTrue);
    // Kein Vorschlag darüber, den sie verlängert: eigene Zeile.
    final s = plan.suggestions
        .where((s) => s.ranges.first.from == DateTime(2027, 3, 22))
        .single;
    expect(s.extension, isFalse);
    expect(s.to, DateTime(2027, 4, 4));
  });

  test('Angebrochene Woche: der Rest wird vorgeschlagen', () {
    // Montag, 20. Dezember 2027 ist vorbei; Heiligabend (Freitag) halb frei.
    final plan = suggestVacation(_calc(),
        year: 2027, budget: 30, after: DateTime(2027, 12, 20));
    final rest = plan.suggestions
        .where((s) => s.ranges.first.from == DateTime(2027, 12, 21))
        .single;
    expect(rest.ranges.single,
        (from: DateTime(2027, 12, 21), to: DateTime(2027, 12, 24)));
    expect(rest.vacationDays, 3.5);
    // Der vergangene Montag gehört nicht zur freien Zeit.
    expect(rest.from, DateTime(2027, 12, 21));
  });

  test('Schließzeit ohne Feiertag wird abgedeckt – nur wenn bevorzugt', () {
    // Kita zu von Mittwoch, 9. bis Freitag, 11. Juni 2027.
    final closure = Absence(
        id: 'kita',
        type: AbsenceType.closure,
        from: DateTime(2027, 6, 9),
        to: DateTime(2027, 6, 11),
        note: 'Kita zu');
    final calc = _calc(state: null, closures: [closure]);
    final plan = suggestVacation(calc, year: 2027, budget: 3, maxBlock: 5);
    final s = plan.suggestions
        .where((s) => s.reasons.contains('Kita zu'))
        .single;
    expect(s.ranges.single,
        (from: DateTime(2027, 6, 9), to: DateTime(2027, 6, 11)));
    expect(s.freeDays, 5);

    final without = suggestVacation(calc,
        year: 2027, budget: 3, maxBlock: 5, preferClosures: false);
    expect(without.suggestions.where((s) => s.reasons.contains('Kita zu')),
        isEmpty);
  });

  test('In denselben Ferien höchstens maxBlock Urlaubstage', () {
    final calc = _calc(school: FederalState.ni);
    final plan =
        suggestVacation(calc, year: 2027, budget: 60, maxBlock: 5);
    // Sommerferien Niedersachsen 2027: 8. Juli bis 18. August.
    var summer = 0.0;
    for (final s in plan.suggestions) {
      for (final r in s.ranges) {
        for (var d = r.from; !d.isAfter(r.to); d = d.add(const Duration(hours: 26))) {
          d = DateTime(d.year, d.month, d.day);
          if (d.weekday < 6 &&
              !d.isBefore(DateTime(2027, 7, 8)) &&
              !d.isAfter(DateTime(2027, 8, 18))) {
            summer++;
          }
        }
      }
    }
    expect(summer, greaterThan(0));
    expect(summer, lessThanOrEqualTo(5));
  });

  test('groupTrips: Verlängerungen beim Urlaub, verbundene Urlaube zusammen',
      () {
    VacationSuggestion s(int from, int to, {bool extension = false}) =>
        VacationSuggestion(
          from: DateTime(2027, 5, from),
          to: DateTime(2027, 5, to),
          ranges: const [],
          vacationDays: 1,
          reasons: const [],
          extension: extension,
        );
    final a = s(1, 4), aLonger = s(1, 7, extension: true);
    final b = s(10, 13), c = s(15, 18);
    final joined = s(10, 18, extension: true);
    expect(groupTrips([]), isEmpty);
    expect(groupTrips([a, aLonger, b, c]), [
      [a, aLonger],
      [b],
      [c],
    ]);
    // Die Verlängerung verbindet b und c, a bleibt für sich.
    expect(groupTrips([a, aLonger, b, c, joined]), [
      [a, aLonger],
      [b, c, joined],
    ]);
  });
}
