import 'package:antatime/models.dart';
import 'package:antatime/reminder.dart';
import 'package:flutter_test/flutter_test.dart';

final _day = DateTime(2026, 11, 9);
DateTime _at(int h, [int m = 0, int s = 0]) =>
    DateTime(_day.year, _day.month, _day.day, h, m, s);

AppData _data(List<WorkSession> sessions,
        {bool enabled = true, bool autoBreak = false}) =>
    AppData(
      sessions: sessions,
      absences: [],
      settings: Settings(
        startDate: DateTime(2026, 1, 1),
        breakReminder: enabled,
        autoBreak: autoBreak,
      ),
    );

WorkSession _s(String id, DateTime start, [DateTime? end]) =>
    WorkSession(id: id, start: start, end: end);

void main() {
  test('Standard: aus, 12–13 Uhr, 30 Minuten', () {
    final s = Settings();
    expect(s.breakReminder, isFalse);
    expect(s.breakReminderFrom, 12 * 60);
    expect(s.breakReminderUntil, 13 * 60);
    expect(s.breakReminderLength, 30);
    final j = Settings.fromJson(Settings(
      breakReminder: true,
      breakReminderFrom: 11 * 60,
      breakReminderUntil: 14 * 60,
      breakReminderLength: 45,
    ).toJson());
    expect(j.breakReminder, isTrue);
    expect(j.breakReminderFrom, 11 * 60);
    expect(j.breakReminderUntil, 14 * 60);
    expect(j.breakReminderLength, 45);
  });

  test('Pause im Zeitraum: Erinnerung nach der eingestellten Länge', () {
    final data = _data([_s('a', _at(8), _at(12, 10))]);
    expect(breakReminderAt(data, _at(12, 15)), _at(12, 40));
  });

  test('ausgeschaltet: keine Erinnerung', () {
    final data = _data([_s('a', _at(8), _at(12, 10))], enabled: false);
    expect(breakReminderAt(data, _at(12, 15)), isNull);
  });

  test('Pause außerhalb des Zeitraums: keine Erinnerung', () {
    expect(breakReminderAt(_data([_s('a', _at(8), _at(11, 59))]), _at(12)),
        isNull);
    expect(breakReminderAt(_data([_s('a', _at(8), _at(13, 1))]), _at(13, 5)),
        isNull);
  });

  test('Grenzen des Zeitraums zählen dazu', () {
    expect(breakReminderAt(_data([_s('a', _at(8), _at(12))]), _at(12)),
        _at(12, 30));
    expect(
        breakReminderAt(_data([_s('a', _at(8), _at(13, 0, 30))]), _at(13, 1)),
        _at(13, 30, 30));
  });

  test('läuft wieder: keine Erinnerung', () {
    final data = _data([
      _s('a', _at(8), _at(12, 10)),
      _s('b', _at(12, 20)),
    ]);
    expect(breakReminderAt(data, _at(12, 25)), isNull);
  });

  test('nach Feierabend: keine Erinnerung', () {
    final data = _data([_s('a', _at(8), _at(12, 10))]);
    expect(breakReminderAt(data, _at(12, 15), stoppedToday: true), isNull);
  });

  test('maßgeblich ist die letzte Pause des Tages', () {
    final data = _data([
      _s('a', _at(8), _at(12, 5)),
      _s('b', _at(12, 20), _at(14)),
    ]);
    expect(breakReminderAt(data, _at(14, 5)), isNull);
  });

  test('Pause von gestern zählt nicht', () {
    final data = _data([
      _s('a', DateTime(2026, 11, 8, 8), DateTime(2026, 11, 8, 12, 10)),
    ]);
    expect(breakReminderAt(data, _at(12, 15)), isNull);
  });

  test('automatische Pause setzt selbst fort: keine Erinnerung', () {
    final auto = _data([_s('a', _at(8), _at(12))], autoBreak: true);
    expect(breakReminderAt(auto, _at(12, 5)), isNull);
    // Selbst pausiert (nicht zur Uhrzeit der automatischen Pause)
    final own = _data([_s('a', _at(8), _at(12, 3))], autoBreak: true);
    expect(breakReminderAt(own, _at(12, 5)), _at(12, 33));
  });
}
