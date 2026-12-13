import 'dart:convert';

import 'package:antatime/balance.dart';
import 'package:antatime/csv_export.dart';
import 'package:antatime/models.dart';
import 'package:antatime/reminder.dart';
import 'package:antatime/sync/sync_records.dart';
import 'package:antatime/vacation_account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Abwesenheit im März 2026 (2.–6. März: Montag bis Freitag).
Absence _absence(String id, AbsenceType type, int from, int to) => Absence(
      id: id,
      type: type,
      from: DateTime(2026, 3, from),
      to: DateTime(2026, 3, to),
    );

Absence _overtime(String id, int from, int to) =>
    _absence(id, AbsenceType.overtime, from, to);

AppData _data({
  List<Absence>? absences,
  List<WorkSession>? sessions,
  double absenceWorkFactor = 1,
}) =>
    AppData(
      sessions: sessions ?? [],
      absences: absences ?? [],
      settings: Settings(
        startDate: DateTime(2026, 3, 2),
        startBalanceMinutes: 20 * 60,
        absenceWorkFactor: absenceWorkFactor,
      ),
    );

/// Acht Stunden Arbeit an jedem Tag von [from] bis [to] im März 2026.
List<WorkSession> _worked(int from, int to) => [
      for (var d = from; d <= to; d++)
        WorkSession(
          id: 's$d',
          start: DateTime(2026, 3, d, 8),
          end: DateTime(2026, 3, d, 16),
        ),
    ];

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  // Montag nach der Woche.
  final now = DateTime(2026, 3, 9, 8);

  group('Stundenkonto', () {
    test('Keine Gutschrift: das Soll geht vom Konto ab', () {
      final calc = BalanceCalculator(
          _data(sessions: _worked(2, 4), absences: [_overtime('o', 5, 6)]),
          now);
      final day = calc.statsFor(DateTime(2026, 3, 5));
      expect(day.absence!.isOvertime, isTrue);
      expect(day.target, const Duration(hours: 8));
      expect(day.credited, Duration.zero);
      expect(day.overtimeTaken, const Duration(hours: 8));
      expect(day.diff, const Duration(hours: -8));
      // 20 h Start, drei Tage gearbeitet, zwei Tage abgebaut.
      expect(calc.balance(), const Duration(hours: 4));
      expect(calc.overtimeOf(_overtime('o', 5, 6)), const Duration(hours: 16));
    });

    test('Wie ein nicht erfasster Arbeitstag – anders als Urlaub', () {
      final empty = BalanceCalculator(_data(sessions: _worked(2, 4)), now);
      final overtime = BalanceCalculator(
          _data(sessions: _worked(2, 4), absences: [_overtime('o', 5, 6)]),
          now);
      final vacation = BalanceCalculator(
          _data(
              sessions: _worked(2, 4),
              absences: [_absence('u', AbsenceType.vacation, 5, 6)]),
          now);
      expect(overtime.balance(), empty.balance());
      expect(vacation.balance(), overtime.balance() + const Duration(hours: 16));
    });

    test('Arbeit zählt normal, ohne Abwesenheits-Faktor', () {
      final calc = BalanceCalculator(
          _data(
            sessions: [
              WorkSession(
                  id: 'w',
                  start: DateTime(2026, 3, 5, 8),
                  end: DateTime(2026, 3, 5, 11)),
            ],
            absences: [_overtime('o', 5, 5)],
            absenceWorkFactor: 1.5,
          ),
          now);
      final day = calc.statsFor(DateTime(2026, 3, 5));
      expect(day.absenceFactor, 1);
      expect(day.bonus, Duration.zero);
      expect(day.diff, const Duration(hours: -5));
      // Zum Vergleich: im Urlaub gilt der Faktor.
      final vacation = BalanceCalculator(
          _data(
            sessions: [
              WorkSession(
                  id: 'w',
                  start: DateTime(2026, 3, 5, 8),
                  end: DateTime(2026, 3, 5, 11)),
            ],
            absences: [_absence('u', AbsenceType.vacation, 5, 5)],
            absenceWorkFactor: 1.5,
          ),
          now);
      expect(vacation.statsFor(DateTime(2026, 3, 5)).absenceFactor, 1.5);
    });

    test('Am Wochenende und an Feiertagen geht nichts ab', () {
      final data = _data(absences: [
        Absence(
            id: 'o',
            type: AbsenceType.overtime,
            from: DateTime(2026, 4, 3),
            to: DateTime(2026, 4, 6)),
      ])
        ..settings.federalState = FederalState.be;
      final calc = BalanceCalculator(data, DateTime(2026, 4, 10));
      // Karfreitag und Ostermontag sind Feiertage, dazwischen Wochenende.
      expect(calc.overtimeOf(data.absences.single), Duration.zero);
      expect(calc.statsFor(DateTime(2026, 4, 3)).overtimeTaken, Duration.zero);
      expect(calc.statsFor(DateTime(2026, 4, 4)).overtimeTaken, Duration.zero);
    });

    test('Heute geht der Abbau schon ab Tagesbeginn ab', () {
      final morning = DateTime(2026, 3, 5, 7);
      final data = _data(sessions: _worked(2, 4));
      final plain = BalanceCalculator(data, morning);
      // Ein noch offener Arbeitstag zählt erst nach Tagesende negativ …
      expect(plain.balanceToday(), Duration.zero);
      // … der Überstundenabbau sofort.
      final calc = BalanceCalculator(
          _data(sessions: _worked(2, 4), absences: [_overtime('o', 5, 5)]),
          morning);
      expect(calc.balanceToday(), const Duration(hours: -8));
      expect(calc.balance(), plain.balance() - const Duration(hours: 8));
      expect(
          calc.diffBetween(DateTime(2026, 3, 2), DateTime(2026, 3, 5)),
          const Duration(hours: -8));
    });
  });

  test('Zählt nicht als Urlaub', () {
    final calc = BalanceCalculator(
        _data(absences: [
          _overtime('o', 2, 3),
          _absence('u', AbsenceType.vacation, 4, 4),
        ]),
        now);
    expect(
        vacationDaysBetween(calc, DateTime(2026, 1, 1), DateTime(2026, 12, 31)),
        1);
    // Belegte Arbeitstage (Anzeige in der Liste) zählen trotzdem.
    expect(calc.workdaysOf(_overtime('o', 2, 3)), 2);
  });

  test('Keine Erinnerungen am Tag des Überstundenabbaus', () {
    final data = _data(absences: [_overtime('o', 5, 5)]);
    expect(isWorkday(data, DateTime(2026, 3, 5)), isFalse);
    expect(isWorkday(data, DateTime(2026, 3, 6)), isTrue);
  });

  test('CSV: Art in der Spalte, Soll als Differenz', () {
    final csv = exportCsv(
        _data(absences: [_overtime('o', 5, 5)]),
        DateTime(2026, 3, 5),
        DateTime(2026, 3, 5),
        now: now);
    final row = csv.trimRight().split('\r\n')[1].split(';');
    expect(row[8], 'Überstundenabbau');
    expect(row[9], '-8,00');
    // Heute schon ab Tagesbeginn.
    final today = exportCsv(_data(absences: [_overtime('o', 5, 5)]),
        DateTime(2026, 3, 5), DateTime(2026, 3, 5),
        now: DateTime(2026, 3, 5, 7));
    expect(today.trimRight().split('\r\n')[1].split(';')[9], '-8,00');
  });

  group('Sync', () {
    test('Eigene Datensatzart „o:“, ältere Versionen übergehen sie', () {
      final data = _data(absences: [
        _overtime('o', 5, 6),
        _absence('u', AbsenceType.vacation, 2, 3),
      ]);
      final records = recordsOf(data);
      expect(records.keys, containsAll(['o:o', 'a:u']));
      expect(records.keys, isNot(contains('a:o')));
      expect(contentOf(data, 'o:o'), records['o:o']);
      expect(contentOf(data, 'a:o'), isNull);
      expect(contentOf(data, 'o:u'), isNull);

      final other = _data();
      applyRecord(other, 'o:o', jsonDecode(records['o:o']!));
      expect(other.absences.single.isOvertime, isTrue);
      applyRecord(other, 'o:o', null, deleted: true);
      expect(other.absences, isEmpty);
    });

    test('Falsche Art unter „a:“ bzw. „o:“ wird abgelehnt', () {
      final data = _data(absences: [
        _overtime('o', 5, 6),
        _absence('u', AbsenceType.vacation, 2, 3),
      ]);
      final records = recordsOf(data);
      final other = _data();
      expect(() => applyRecord(other, 'a:o', jsonDecode(records['o:o']!)),
          throwsFormatException);
      expect(() => applyRecord(other, 'o:u', jsonDecode(records['a:u']!)),
          throwsFormatException);
      expect(other.absences, isEmpty);
    });

    test('Art gewechselt: Reihenfolge von Löschung und Neuanlage egal', () {
      final before = recordsOf(_data(
          absences: [_absence('x', AbsenceType.vacation, 2, 3)]));
      final after = recordsOf(_data(absences: [_overtime('x', 2, 3)]));
      expect(before.keys.where((k) => k.endsWith(':x')), ['a:x']);
      expect(after.keys.where((k) => k.endsWith(':x')), ['o:x']);

      for (final deleteFirst in [true, false]) {
        final other = _data();
        applyRecord(other, 'a:x', jsonDecode(before['a:x']!));
        void delete() => applyRecord(other, 'a:x', null, deleted: true);
        void add() => applyRecord(other, 'o:x', jsonDecode(after['o:x']!));
        if (deleteFirst) {
          delete();
          add();
        } else {
          add();
          delete();
        }
        expect(other.absences.single.isOvertime, isTrue, reason: '$deleteFirst');
      }
    });

    test('Ältere Version würde den Typ als „Andere“ lesen', () {
      // Darum die eigene Datensatzart: Unbekannte Typen werden zu „Andere
      // Abwesenheit“ – mit Gutschrift.
      final a = Absence.fromJson({
        'id': 'x',
        'type': 'irgendwas',
        'from': '2026-03-02',
        'to': '2026-03-02',
      });
      expect(a.type, AbsenceType.other);
      expect(SyncState.schema, greaterThanOrEqualTo(3));
    });
  });

  test('Eintragbar und mit Label', () {
    expect(AbsenceType.editable, contains(AbsenceType.overtime));
    expect(AbsenceType.selectable, contains(AbsenceType.overtime));
    expect(AbsenceType.overtime.label, 'Überstundenabbau');
    final json = _overtime('o', 2, 2).toJson();
    expect(json['type'], 'overtime');
    expect(Absence.fromJson(json).isOvertime, isTrue);
  });
}
