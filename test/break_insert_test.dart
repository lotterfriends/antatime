import 'package:antatime/break_insert.dart';
import 'package:antatime/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final day = DateTime(2026, 11, 2);
  DateTime at(int h, [int m = 0, int s = 0]) =>
      DateTime(day.year, day.month, day.day, h, m, s);
  final now = at(20);
  WorkSession s(String id, DateTime start, DateTime? end, {String? note}) =>
      WorkSession(id: id, start: start, end: end, note: note);
  List<String> spans(List<WorkSession> list) => [
        for (final x in list)
          '${x.id} ${x.start.hour}:${x.start.minute}-'
              '${x.end == null ? 'läuft' : '${x.end!.hour}:${x.end!.minute}'}'
      ];

  group('Vorschlag', () {
    test('30 Minuten in der Mitte der längsten Arbeitszeit', () {
      final d = defaultBreak([
        s('a', at(8), at(9)),
        s('b', at(10), at(16)),
      ], day, now);
      expect(d, (at(12, 45), at(13, 15)));
    });

    test('auf ganze Minuten, auch bei laufender Arbeitszeit', () {
      final d = defaultBreak([s('a', at(8, 0, 20), null)], day, at(12, 0, 50));
      expect(d, (at(9, 45), at(10, 15)));
      expect(d!.$1.second, 0);
    });

    test('nur wenn eine Arbeitszeit länger als 30 Minuten ist', () {
      expect(defaultBreak([s('a', at(8), at(8, 30))], day, now), isNull);
      expect(defaultBreak([s('a', at(8), at(8, 31))], day, now), isNotNull);
      expect(defaultBreak([], day, now), isNull);
      // Arbeitszeiten anderer Tage zählen nicht.
      expect(
          defaultBreak([s('a', at(8), at(16))],
              DateTime(2026, 11, 3), now.add(const Duration(days: 1))),
          isNull);
    });
  });

  group('Pause eintragen', () {
    test('mittendrin: Arbeitszeit wird getrennt', () {
      final list = [s('a', at(8), at(16), note: 'Notiz')];
      final r = insertBreak(list, at(12), at(12, 30), id: () => 'neu')!;
      expect(spans(r), ['a 8:0-12:0', 'neu 12:30-16:0']);
      expect(r.first.note, 'Notiz');
      expect(r.last.note, isNull);
      // Die übergebene Liste bleibt unverändert.
      expect(spans(list), ['a 8:0-16:0']);
    });

    test('über Ende bzw. Beginn: Arbeitszeiten werden verkürzt', () {
      final r = insertBreak([
        s('a', at(8), at(12)),
        s('b', at(12, 10), at(16)),
      ], at(11, 30), at(12, 30))!;
      expect(spans(r), ['a 8:0-11:30', 'b 12:30-16:0']);
    });

    test('ganz in der Pause: Arbeitszeit wird entfernt', () {
      final r = insertBreak([
        s('a', at(8), at(11)),
        s('b', at(11, 10), at(11, 20)),
        s('c', at(11, 30), at(16)),
      ], at(11), at(11, 30))!;
      expect(spans(r), ['a 8:0-11:0', 'c 11:30-16:0']);
    });

    test('laufende Arbeitszeit läuft nach der Pause weiter', () {
      final r =
          insertBreak([s('a', at(8), null)], at(12), at(12, 30), id: () => 'n')!;
      expect(spans(r), ['a 8:0-12:0', 'n 12:30-läuft']);
      final late = insertBreak([s('a', at(12, 10), null)], at(12), at(12, 30))!;
      expect(spans(late), ['a 12:30-läuft']);
    });

    test('ohne Arbeitszeit in der Pause: nichts zu tun', () {
      expect(insertBreak([s('a', at(8), at(12))], at(12), at(12, 30)), isNull);
      expect(insertBreak([s('a', at(13), at(16))], at(12), at(13)), isNull);
    });

    test('Prüfung der Zeiten', () {
      expect(validateBreak(at(12), at(12), now), isNotNull);
      expect(validateBreak(at(12, 30), at(12), now), isNotNull);
      expect(validateBreak(at(19, 45), at(20, 15), now), isNotNull);
      expect(validateBreak(at(12), at(12, 30), now), isNull);
    });

    test('Arbeitszeit des Tages', () {
      final list = [s('a', at(8), at(16))];
      final r = insertBreak(list, at(12), at(12, 30))!;
      expect(workedOn(list, day, now), const Duration(hours: 8));
      expect(workedOn(r, day, now), const Duration(hours: 7, minutes: 30));
      expect(sessionsOn(r, day, now), hasLength(2));
    });
  });
}
