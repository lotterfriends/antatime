import 'package:antatime/balance.dart';
import 'package:antatime/free_day.dart';
import 'package:antatime/home_widget.dart';
import 'package:antatime/models.dart';
import 'package:flutter_test/flutter_test.dart';

AppData _data({List<Absence> absences = const [], Set<int>? workdays}) =>
    AppData(
      sessions: [],
      absences: [...absences],
      settings: Settings(
        startDate: DateTime(2026, 1, 1),
        workdays: workdays,
        federalState: FederalState.be,
      ),
    );

FreeDay? _free(AppData data, DateTime day) =>
    freeDayOn(BalanceCalculator(data, day), day);

void main() {
  test('Arbeitstag ist nicht frei', () {
    // Montag
    expect(_free(_data(), DateTime(2026, 12, 14)), isNull);
  });

  test('Wochenende', () {
    expect(
      _free(_data(), DateTime(2026, 12, 19)),
      const FreeDay('weekend', 'Wochenende', 'Schönes Wochenende!'),
    );
  });

  test('freier Wochentag laut Einstellungen', () {
    final data = _data(workdays: {1, 2, 3, 4});
    expect(_free(data, DateTime(2026, 12, 18))?.label, 'Freier Tag');
    expect(_free(data, DateTime(2026, 12, 17)), isNull);
  });

  test('Feiertag mit Namen, halber Feiertag zählt nicht', () {
    final xmas = _free(_data(), DateTime(2026, 12, 25));
    expect(xmas?.kind, 'holiday');
    expect(xmas?.label, contains('Weihnacht'));
    // Heiligabend ist standardmäßig nur halb frei.
    expect(_free(_data(), DateTime(2026, 12, 24)), isNull);
  });

  test('Abwesenheiten', () {
    Absence a(AbsenceType t) => Absence(
      id: t.name,
      type: t,
      from: DateTime(2026, 12, 14),
      to: DateTime(2026, 12, 14),
    );
    final day = DateTime(2026, 12, 14);
    expect(
      _free(_data(absences: [a(AbsenceType.vacation)]), day),
      const FreeDay('vacation', 'Urlaub', 'Schönen Urlaub!'),
    );
    expect(
      _free(_data(absences: [a(AbsenceType.sick)]), day)?.wish,
      'Gute Besserung!',
    );
    expect(
      _free(_data(absences: [a(AbsenceType.overtime)]), day)?.kind,
      'overtime',
    );
    expect(_free(_data(absences: [a(AbsenceType.other)]), day)?.kind, 'other');
  });

  test('freeDaysAhead: nach Tag, nur freie Tage', () {
    final days = freeDaysAhead(_data(), DateTime(2026, 12, 18, 10), days: 3);
    expect(days.keys, ['2026-12-19', '2026-12-20']);
    expect(days['2026-12-19'], {
      'kind': 'weekend',
      'label': 'Wochenende',
      'wish': 'Schönes Wochenende!',
    });
  });

  test('Stand fürs Widget enthält die freien Tage', () {
    final s = homeWidgetSnapshot(_data(), DateTime(2026, 12, 18, 10));
    final free = s['freeDays'] as Map;
    expect(free.containsKey('2026-12-19'), isTrue);
    expect(free.containsKey('2026-12-18'), isFalse);
  });
}
