import 'package:antatime/break_insert.dart';
import 'package:antatime/models.dart';
import 'package:antatime/widgets/pause_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  final day = DateTime(2026, 11, 2);
  DateTime at(int h, [int m = 0]) => day.add(Duration(hours: h, minutes: m));
  final now = at(18);

  List<WorkSession> sessions({bool running = false}) => [
        WorkSession(id: 'a', start: at(8), end: at(12), projectId: 'p1'),
        WorkSession(
            id: 'b',
            start: at(12, 30),
            end: running ? null : at(16),
            note: 'Telefonat'),
      ];

  test('Pause verschieben: beide Arbeitszeiten bleiben, mit Projekt und Notiz',
      () {
    final before = sessions();
    final result = movePause(before, 'a', 'b', at(11, 45), at(12, 45))!;
    expect(result.map((s) => s.id), ['a', 'b']);
    expect(result[0].end, at(11, 45));
    expect(result[1].start, at(12, 45));
    expect(result[0].projectId, 'p1');
    expect(result[1].note, 'Telefonat');
    // Die Vorlage bleibt unverändert.
    expect(before[0].end, at(12));
    expect(movePause(before, 'a', 'x', at(11), at(12)), isNull);
    expect(movePause(before, 'a', 'a', at(11), at(12)), isNull);
  });

  test('Pause verschieben: bleibt innerhalb der beiden Arbeitszeiten', () {
    final s = sessions();
    String? check(DateTime from, DateTime to) =>
        validatePauseMove(s[0], s[1], from, to, now);
    expect(check(at(11), at(13)), isNull);
    expect(check(at(13), at(13)), contains('nach dem Beginn'));
    expect(check(at(8), at(9)), contains('nach 08:00'));
    expect(check(at(15), at(16)), contains('vor 16:00'));
    // Läuft die Arbeitszeit danach noch, darf die Pause bis jetzt reichen.
    final r = sessions(running: true);
    expect(validatePauseMove(r[0], r[1], at(17), at(18), now), isNull);
    expect(validatePauseMove(r[0], r[1], at(17), at(18, 1), now),
        contains('Zukunft'));
  });

  test('Tagesbalken: Bereich auf volle Stunden', () {
    expect(pauseBarRange(sessions(), day, now), (at(8), at(16)));
    final odd = [WorkSession(id: 'a', start: at(8, 20), end: at(12, 5))];
    expect(pauseBarRange(odd, day, now), (at(8), at(13)));
    expect(pauseBarRange(const [], day, now), isNull);
  });

  test('Tagesbalken: Pause ziehen rastet ein und bleibt im Bereich', () {
    final limits = (at(8), at(16));
    const min = Duration(minutes: 1);
    // Verschieben: Die Länge bleibt, das Ergebnis liegt auf dem Raster.
    expect(dragPause(PauseDrag.move, (at(11, 26), at(11, 56)), min * 12, limits),
        (at(11, 40), at(12, 10)));
    // Ohne spürbare Bewegung bleibt auch eine krumme Zeit, wie sie ist.
    expect(dragPause(PauseDrag.move, (at(11, 26), at(11, 56)), min * 2, limits),
        (at(11, 26), at(11, 56)));
    // An den Rändern des Tages ist Schluss.
    expect(dragPause(PauseDrag.move, (at(12), at(12, 30)), min * 600, limits),
        (at(15, 30), at(16)));
    expect(dragPause(PauseDrag.move, (at(12), at(12, 30)), -min * 600, limits),
        (at(8), at(8, 30)));
    // Beginn und Ende einzeln; mindestens fünf Minuten bleiben.
    expect(dragPause(PauseDrag.start, (at(12), at(12, 30)), -min * 14, limits),
        (at(11, 45), at(12, 30)));
    expect(dragPause(PauseDrag.start, (at(12), at(12, 30)), min * 90, limits),
        (at(12, 25), at(12, 30)));
    expect(dragPause(PauseDrag.end, (at(12), at(12, 30)), min * 16, limits),
        (at(12), at(12, 45)));
    expect(dragPause(PauseDrag.end, (at(12), at(12, 30)), -min * 90, limits),
        (at(12), at(12, 5)));
  });

  test('Laufende Pause: Arbeitszeit davor und früherer Beginn', () {
    final s = sessions();
    // Zuletzt beendet, heute, nichts läuft.
    expect(pausedAfter(s, now)!.id, 'b');
    expect(pausedAfter(sessions(running: true), now), isNull);
    expect(pausedAfter(const [], now), isNull);
    // Am nächsten Tag ist das keine Pause mehr.
    expect(pausedAfter(s, now.add(const Duration(days: 1))), isNull);

    final last = s[1];
    expect(validatePauseStart(last, at(15, 40), now), isNull);
    // Die Arbeitszeit davor darf nicht verschwinden.
    expect(validatePauseStart(last, at(12, 30), now), contains('nach 12:30'));
    expect(validatePauseStart(last, at(18, 1), now), contains('Zukunft'));
  });
}
