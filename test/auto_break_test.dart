import 'package:antatime/auto_break.dart';
import 'package:antatime/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime t(int h, [int m = 0]) => DateTime(2026, 11, 30, h, m);

  AppData data(List<WorkSession> sessions, {bool enabled = true}) => AppData(
        sessions: sessions,
        absences: [],
        settings: Settings(startDate: DateTime(2026, 1, 1))
          ..autoBreak = enabled,
      );

  test('Standard: aus, 12:00 Uhr, 30 Minuten', () {
    final s = Settings();
    expect(s.autoBreak, isFalse);
    expect(s.autoBreakMinutes, 12 * 60);
    expect(s.autoBreakLength, 30);
    final j = Settings.fromJson(
        (Settings()..autoBreak = true..autoBreakMinutes = 735..autoBreakLength = 45)
            .toJson());
    expect((j.autoBreak, j.autoBreakMinutes, j.autoBreakLength),
        (true, 735, 45));
  });

  test('ausgeschaltet: nichts passiert', () {
    final d = data([WorkSession(id: 'a', start: t(8))], enabled: false);
    final r = applyAutoBreak(d, t(12, 5), AutoBreakStep.none);
    expect(r.changed, isFalse);
    expect(d.running, isNotNull);
  });

  test('vor Pausenbeginn: nichts passiert', () {
    final d = data([WorkSession(id: 'a', start: t(8))]);
    final r = applyAutoBreak(d, t(11, 59), AutoBreakStep.none);
    expect(r, (step: AutoBreakStep.none, changed: false));
  });

  test('pausiert um 12:00 und setzt um 12:30 fort', () {
    final d = data([WorkSession(id: 'a', start: t(8))]);
    var r = applyAutoBreak(d, t(12), AutoBreakStep.none);
    expect(r, (step: AutoBreakStep.paused, changed: true));
    expect(d.running, isNull);
    expect(d.sessions.single.end, t(12));

    r = applyAutoBreak(d, t(12, 29), r.step);
    expect(r, (step: AutoBreakStep.paused, changed: false));

    r = applyAutoBreak(d, t(12, 30), r.step);
    expect(r, (step: AutoBreakStep.done, changed: true));
    expect(d.running!.start, t(12, 30));
    expect(d.sessions, hasLength(2));

    r = applyAutoBreak(d, t(15), r.step);
    expect(r.changed, isFalse);
  });

  test('verpasste Pause wird nachgeholt (laufend)', () {
    final d = data([WorkSession(id: 'a', start: t(8))]);
    final r = applyAutoBreak(d, t(14), AutoBreakStep.none);
    expect(r, (step: AutoBreakStep.done, changed: true));
    expect(d.sessions.first.end, t(12));
    expect(d.running!.start, t(12, 30));
  });

  test('verpasste Pause wird aus beendeter Arbeitszeit geschnitten', () {
    final d = data([WorkSession(id: 'a', start: t(8), end: t(16))]);
    applyAutoBreak(d, t(17), AutoBreakStep.none);
    expect(d.sessions.map((s) => (s.start, s.end)),
        [(t(8), t(12)), (t(12, 30), t(16))]);
  });

  test('selbst in der Pausenzeit pausiert: nichts abschneiden', () {
    final d = data([
      WorkSession(id: 'a', start: t(8), end: t(12, 20)),
      WorkSession(id: 'b', start: t(12, 50)),
    ]);
    final r = applyAutoBreak(d, t(14), AutoBreakStep.none);
    expect(r, (step: AutoBreakStep.done, changed: false));
    expect(d.sessions.map((s) => (s.start, s.end)),
        [(t(8), t(12, 20)), (t(12, 50), null)]);
  });

  test('genau am Ende der Pause selbst pausiert: nichts abschneiden', () {
    final d = data([WorkSession(id: 'a', start: t(8), end: t(12, 30))]);
    final r = applyAutoBreak(d, t(17), AutoBreakStep.none);
    expect(r, (step: AutoBreakStep.done, changed: false));
    expect(d.sessions.single.end, t(12, 30));
  });

  test('Arbeitsbeginn nach Pausenbeginn: keine Pause', () {
    final d = data([WorkSession(id: 'a', start: t(12, 10))]);
    final r = applyAutoBreak(d, t(13), AutoBreakStep.none);
    expect(r.changed, isFalse);
    expect(d.running!.start, t(12, 10));
  });

  test('Arbeitszeit vom Vortag bleibt unberührt', () {
    final d = data([
      WorkSession(id: 'a', start: DateTime(2026, 11, 29, 8)),
    ]);
    final r = applyAutoBreak(d, t(13), AutoBreakStep.none);
    expect(r.changed, isFalse);
  });

  test('selbst früher fortgesetzt: nicht noch einmal starten', () {
    final d = data([
      WorkSession(id: 'a', start: t(8), end: t(12)),
      WorkSession(id: 'b', start: t(12, 10), end: t(12, 20)),
    ]);
    final r = applyAutoBreak(d, t(12, 30), AutoBreakStep.paused);
    expect(r, (step: AutoBreakStep.done, changed: false));
    expect(d.running, isNull);
  });

  test('Beginn der Pause verlegt: Es geht im selben Projekt weiter', () {
    // „Pause seit … → 10 min früher“ während der automatischen Pause.
    final d = data([
      WorkSession(id: 'frueh', start: t(7), end: t(7, 30), projectId: 'p2'),
      WorkSession(id: 'a', start: t(8), end: t(11, 50), projectId: 'p1'),
    ]);
    final r = applyAutoBreak(d, t(12, 30), AutoBreakStep.paused);
    expect(r, (step: AutoBreakStep.done, changed: true));
    expect(d.running!.start, t(12, 30));
    expect(d.running!.projectId, 'p1');
  });

  test('Feierabend in der Pause: nicht fortsetzen', () {
    final d = data([WorkSession(id: 'a', start: t(8), end: t(12))]);
    final r = applyAutoBreak(d, t(12, 30), AutoBreakStep.paused,
        stoppedToday: true);
    expect(r, (step: AutoBreakStep.done, changed: false));
    expect(d.running, isNull);
  });

  test('erledigt: nur einmal am Tag', () {
    final d = data([WorkSession(id: 'a', start: t(8))]);
    final r = applyAutoBreak(d, t(13), AutoBreakStep.done);
    expect(r.changed, isFalse);
    expect(d.running!.start, t(8));
  });

  test('autoBreakPending: nur wenn etwas zu tun ist', () {
    final idle = data([WorkSession(id: 'a', start: t(13))]);
    expect(autoBreakPending(idle, t(11), AutoBreakStep.none), isFalse);
    // Keine Arbeitszeit über den Pausenbeginn: nichts zu tun, nicht laden.
    expect(autoBreakPending(idle, t(14), AutoBreakStep.none), isFalse);

    final running = data([WorkSession(id: 'a', start: t(8))]);
    expect(autoBreakPending(running, t(11, 59), AutoBreakStep.none), isFalse);
    expect(autoBreakPending(running, t(12), AutoBreakStep.none), isTrue);
    expect(autoBreakPending(running, t(12), AutoBreakStep.done), isFalse);
    // Unverändert geprüft.
    expect(running.running!.start, t(8));

    final paused = data([WorkSession(id: 'a', start: t(8), end: t(12))]);
    expect(autoBreakPending(paused, t(12, 29), AutoBreakStep.paused), isFalse);
    expect(autoBreakPending(paused, t(12, 30), AutoBreakStep.paused), isTrue);

    final off = data([WorkSession(id: 'a', start: t(8))], enabled: false);
    expect(autoBreakPending(off, t(12, 5), AutoBreakStep.none), isFalse);
  });
}
