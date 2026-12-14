import 'package:antatime/home_widget.dart';
import 'package:antatime/models.dart';
import 'package:flutter_test/flutter_test.dart';

AppData _data(List<WorkSession> sessions, {bool deduct = false}) => AppData(
      sessions: sessions,
      absences: [],
      settings: Settings(
        startDate: DateTime(2026, 1, 1),
        labourLaw: deduct,
        labourLawDeductBreaks: deduct,
      ),
    );

int _ms(DateTime t) => t.millisecondsSinceEpoch;

void main() {
  final now = DateTime(2026, 11, 9, 12);

  test('ohne Arbeitszeit: nichts gearbeitet, kein Beginn', () {
    final s = homeWidgetSnapshot(_data([]), now);
    expect(s['at'], _ms(now));
    expect(s['worked'], 0);
    expect(s['running'], false);
    expect(s['since'], isNull);
    expect(s['standstill'], 0);
  });

  test('laufend: heutige Zeit und Beginn der laufenden Arbeitszeit', () {
    final s = homeWidgetSnapshot(
        _data([
          WorkSession(
              id: 'a',
              start: DateTime(2026, 11, 9, 8),
              end: DateTime(2026, 11, 9, 9)),
          WorkSession(id: 'b', start: DateTime(2026, 11, 9, 10)),
        ]),
        now);
    expect(s['worked'], const Duration(hours: 3).inMilliseconds);
    expect(s['running'], true);
    expect(s['since'], _ms(DateTime(2026, 11, 9, 10)));
  });

  test('pausiert: Beginn der Pause ist das Ende der letzten Arbeitszeit', () {
    final s = homeWidgetSnapshot(
        _data([
          WorkSession(
              id: 'a',
              start: DateTime(2026, 11, 9, 8),
              end: DateTime(2026, 11, 9, 11, 30)),
        ]),
        now);
    expect(s['worked'], const Duration(hours: 3, minutes: 30).inMilliseconds);
    expect(s['running'], false);
    expect(s['since'], _ms(DateTime(2026, 11, 9, 11, 30)));
  });

  test('über Mitternacht zählt nur der Teil von heute', () {
    final s = homeWidgetSnapshot(
        _data([WorkSession(id: 'a', start: DateTime(2026, 11, 8, 23))]),
        DateTime(2026, 11, 9, 1));
    expect(s['worked'], const Duration(hours: 1).inMilliseconds);
    expect(s['since'], _ms(DateTime(2026, 11, 8, 23)));
  });

  test('Pausenabzug: die Zeit steht still, bis die Pause abgezogen ist', () {
    // 6:10 h ohne Pause: 10 Minuten werden abgezogen, die Zeit steht bei
    // 6:00 h, bis 6:30 h erfasst sind – also noch 20 Minuten.
    final s = homeWidgetSnapshot(
        _data([WorkSession(id: 'a', start: DateTime(2026, 11, 9, 6))],
            deduct: true),
        DateTime(2026, 11, 9, 12, 10));
    expect(s['worked'], const Duration(hours: 6).inMilliseconds);
    expect(s['standstill'], const Duration(minutes: 20).inMilliseconds);
  });

  test('ohne Pausenabzug steht nichts still', () {
    final s = homeWidgetSnapshot(
        _data([WorkSession(id: 'a', start: DateTime(2026, 11, 9, 6))]),
        DateTime(2026, 11, 9, 12, 10));
    expect(s['worked'],
        const Duration(hours: 6, minutes: 10).inMilliseconds);
    expect(s['standstill'], 0);
  });
}
