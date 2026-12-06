import 'package:antatime/balance.dart';
import 'package:antatime/models.dart';
import 'package:antatime/school_holidays.dart';
import 'package:antatime/school_holidays_data.dart';
import 'package:antatime/sync/sync_records.dart';
import 'package:flutter_test/flutter_test.dart';

AppData _data({FederalState? school, List<Absence>? absences}) => AppData(
      sessions: [],
      absences: absences ?? [],
      settings: Settings(
        startDate: DateTime(2026, 7, 1),
        schoolHolidayState: school,
      ),
    );

void main() {
  test('Tabelle: jedes Bundesland, gültige und sortierte Zeiträume', () {
    expect(schoolHolidayData.keys.toSet(),
        FederalState.values.map((s) => s.name).toSet());
    for (final state in FederalState.values) {
      final list = schoolHolidaysFor(state);
      expect(list, isNotEmpty, reason: state.name);
      for (var i = 0; i < list.length; i++) {
        final h = list[i];
        expect(h.to.isBefore(h.from), isFalse, reason: '${state.name} $i');
        // Kein Zeitraum länger als die längsten Sommerferien samt Puffer.
        expect(h.to.difference(h.from).inDays, lessThan(60),
            reason: '${state.name} $i');
        expect(h.name.trim(), isNotEmpty);
        if (i > 0) {
          expect(h.from.isBefore(list[i - 1].from), isFalse,
              reason: '${state.name} $i');
        }
      }
      // Jedes Jahr bis zum letzten bekannten hat Sommerferien.
      final until = schoolHolidaysKnownUntil(state)!;
      for (var y = 2024; y <= until && y <= 2029; y++) {
        expect(
            list.any((h) => h.name == 'Sommerferien' && h.from.year == y), isTrue,
            reason: '${state.name} $y');
      }
    }
  });

  test('Ohne Auswahl gibt es keine Schulferien', () {
    final calc = BalanceCalculator(_data(), DateTime(2026, 7, 20, 8));
    expect(calc.closuresFor(DateTime(2026, 7, 20)), isEmpty);
    expect(calc.schoolHolidaysIn(2026), isEmpty);
    expect(schoolHolidaysFor(null), isEmpty);
  });

  test('Sommerferien je Bundesland', () {
    // Niedersachsen 2026: 2. Juli bis 12. August.
    final ni = BalanceCalculator(
        _data(school: FederalState.ni), DateTime(2026, 7, 20, 8));
    expect(ni.closuresFor(DateTime(2026, 7, 1)), isEmpty);
    final first = ni.closuresFor(DateTime(2026, 7, 2));
    expect(first.single.label, 'Sommerferien');
    expect(first.single.isClosure, isTrue);
    expect(first.single.id, startsWith(schoolHolidayIdPrefix));
    expect(ni.closuresFor(DateTime(2026, 8, 12)), hasLength(1));
    expect(ni.closuresFor(DateTime(2026, 8, 13)), isEmpty);

    // Bayern hat am 20. Juli 2026 noch keine Ferien.
    final by = BalanceCalculator(
        _data(school: FederalState.by), DateTime(2026, 7, 20, 8));
    expect(by.closuresFor(DateTime(2026, 7, 20)), isEmpty);
  });

  test('Schulferien berühren das Stundenkonto nicht', () {
    final now = DateTime(2026, 7, 20, 8);
    final without = BalanceCalculator(_data(), now);
    final with_ = BalanceCalculator(_data(school: FederalState.ni), now);
    expect(with_.absenceFor(DateTime(2026, 7, 6)), isNull);
    expect(with_.balance(), without.balance());
    expect(with_.statsFor(DateTime(2026, 7, 6)).target,
        without.statsFor(DateTime(2026, 7, 6)).target);
  });

  test('Ferien über den Jahreswechsel stehen in beiden Jahren', () {
    final calc = BalanceCalculator(
        _data(school: FederalState.ni), DateTime(2026, 12, 6, 8));
    final in26 = calc.schoolHolidaysIn(2026);
    final in27 = calc.schoolHolidaysIn(2027);
    final xmas = in26.where((a) => a.from == DateTime(2026, 12, 23)).single;
    expect(in27, contains(xmas));
    // Dieselben Objekte: lassen sich als Menge zusammenführen.
    expect({...in26, ...in27}.length, in26.length + in27.length - 1);
  });

  test('Einstellung wird gespeichert und synchronisiert', () {
    final s = Settings(schoolHolidayState: FederalState.sh);
    expect(Settings.fromJson(s.toJson()).schoolHolidayState, FederalState.sh);
    expect(Settings.fromJson(Settings().toJson()).schoolHolidayState, isNull);
    expect(Settings.periodFields, isNot(contains('schoolHolidayState')));

    final a = _data(school: FederalState.sh), b = _data();
    expect(recordsOf(a)['c:schoolHolidayState'], '"sh"');
    applyRecord(b, 'c:schoolHolidayState', 'sh', deleted: false);
    expect(b.settings.schoolHolidayState, FederalState.sh);
    applyRecord(b, 'c:schoolHolidayState', null, deleted: false);
    expect(b.settings.schoolHolidayState, isNull);
  });
}
