import 'package:antatime/app_state.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/session_split.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Überschneidende Arbeitszeiten desselben Projekts werden zu einem Block
/// zusammengefasst – beim Bearbeiten/Nacherfassen und beim Sync.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  DateTime t(int h, [int m = 0]) => DateTime(2026, 11, 23, h, m);
  final now = t(18);
  AppData make(List<WorkSession> s, {bool projects = true}) => AppData(
        sessions: s,
        absences: [],
        settings: Settings(projectBooking: projects),
        projects: [
          Project(id: 'p1', name: 'Kunde A'),
          Project(id: 'p2', name: 'Intern'),
        ],
      );
  List<(String, DateTime, DateTime?)> times(AppData d) =>
      [for (final s in d.sessions) (s.id, s.start, s.end)];

  group('mergeSameProject', () {
    test('fasst überschneidende Zeiten desselben Projekts zusammen', () {
      final d = make([
        WorkSession(id: 'a', start: t(8), end: t(10), projectId: 'p1',
            note: 'Konzept'),
        WorkSession(id: 'b', start: t(11), end: t(12), projectId: 'p2'),
        WorkSession(id: 'c', start: t(13), end: t(14), projectId: 'p1'),
      ]);
      final s = WorkSession(
          id: 'n', start: t(9), end: t(10, 30), projectId: 'p1', note: 'Mail');
      final absorbed = mergeSameProject(d, s, now);
      expect(absorbed.map((a) => a.id), ['a']);
      expect((s.start, s.end), (t(8), t(10, 30)));
      expect(s.note, 'Mail\nKonzept');
      d.sessions.removeWhere(absorbed.contains);
      expect(validateSession(d, s, now), isNull);
    });

    test('umfasst mehrere und überdeckt ganz', () {
      final d = make([
        WorkSession(id: 'a', start: t(8), end: t(9), projectId: 'p1'),
        WorkSession(id: 'b', start: t(10), end: t(11), projectId: 'p1'),
      ]);
      final s =
          WorkSession(id: 'n', start: t(8, 30), end: t(10, 30), projectId: 'p1');
      expect(mergeSameProject(d, s, now).map((a) => a.id), ['a', 'b']);
      expect((s.start, s.end), (t(8), t(11)));

      final inner =
          WorkSession(id: 'i', start: t(8, 15), end: t(8, 45), projectId: 'p1');
      expect(mergeSameProject(d, inner, now).single.id, 'a');
      expect((inner.start, inner.end), (t(8), t(9)));
    });

    test('mit laufender Zeit läuft der Block weiter', () {
      final d = make([WorkSession(id: 'r', start: t(13), projectId: 'p1')]);
      final s =
          WorkSession(id: 'n', start: t(11), end: t(13, 30), projectId: 'p1');
      expect(mergeSameProject(d, s, now).single.id, 'r');
      expect((s.start, s.end), (t(11), null));
      d.sessions.clear();
      expect(validateSession(d, s, now), isNull);
    });

    test('andere Projekte, Angrenzendes und ohne Projekte: nichts', () {
      final d = make([
        WorkSession(id: 'a', start: t(8), end: t(10), projectId: 'p2'),
        WorkSession(id: 'b', start: t(10), end: t(11), projectId: 'p1'),
      ]);
      final s = WorkSession(id: 'n', start: t(9), end: t(10), projectId: 'p1');
      expect(mergeSameProject(d, s, now), isEmpty);
      expect(validateSession(d, s, now), contains('Überschneidet sich'));

      final off = make([
        WorkSession(id: 'a', start: t(8), end: t(10)),
      ], projects: false);
      final o = WorkSession(id: 'n', start: t(9), end: t(11));
      expect(mergeSameProject(off, o, now), isEmpty);
      expect((o.start, o.end), (t(9), t(11)));
    });
  });

  test('ungültige Eingabe wird nicht zusammengefasst', () {
    final d = make([
      WorkSession(id: 'a', start: t(8), end: t(12), projectId: 'p1'),
    ]);
    final typo =
        WorkSession(id: 'n', start: t(10), end: t(9), projectId: 'p1');
    expect(mergeSameProject(d, typo, now), isEmpty);
    expect(validateSession(d, typo, now), contains('nach dem Beginn'));

    final running = make([WorkSession(id: 'r', start: t(8), projectId: 'p1')]);
    final future =
        WorkSession(id: 'n', start: t(13), end: t(19), projectId: 'p1');
    expect(mergeSameProject(running, future, now), isEmpty);
    expect(validateSession(running, future, now), contains('Zukunft'));
  });

  group('App: Speichern', () {
    Future<AppState> app(List<WorkSession> sessions) async {
      await initializeDateFormatting('de_DE');
      final repo = Repository();
      final state = AppState(repo, await repo.load());
      addTearDown(state.dispose);
      await state.importData(make(sessions)
        ..settings.startDate = DateTime(2026, 11, 1));
      return state;
    }

    test('Nacherfassen im selben Projekt ergibt einen Block', () async {
      final state = await app([
        WorkSession(id: 'a', start: t(8), end: t(10), projectId: 'p1'),
        WorkSession(id: 'b', start: t(12), end: t(14), projectId: 'p2'),
      ]);
      expect(
          await state.upsertSession(WorkSession(
              id: 'n', start: t(9), end: t(11), projectId: 'p1')),
          isNull);
      expect(times(state.data), [
        ('n', t(8), t(11)),
        ('b', t(12), t(14)),
      ]);
      final loaded = await Repository().load();
      expect(times(loaded), times(state.data));
    });

    test('Bearbeiten im selben Projekt ergibt einen Block', () async {
      final a = WorkSession(id: 'a', start: t(8), end: t(10), projectId: 'p1');
      final state = await app([
        a.copy(),
        WorkSession(id: 'b', start: t(11), end: t(12), projectId: 'p1'),
      ]);
      expect(
          await state.upsertSession(a.copy()..end = t(11, 30), original: a),
          isNull);
      expect(times(state.data), [('a', t(8), t(12))]);
    });

    test('Aufteilen im selben Projekt: eine Zeit geht nur einmal auf',
        () async {
      final a = WorkSession(id: 'a', start: t(8), end: t(9), projectId: 'p1');
      final state = await app([
        a.copy(),
        WorkSession(id: 'x', start: t(9, 30), end: t(10, 30), projectId: 'p1'),
      ]);
      final r = splitSession(
          a.copy()..end = t(12),
          [SplitCut(id: 'b', minute: 10 * 60, projectId: 'p1')],
          now);
      expect(r.error, isNull);
      expect(
          await state.upsertSession(r.parts.first,
              original: a, more: r.parts.sublist(1)),
          isNull);
      expect(times(state.data), [('b', t(8), t(12))]);
    });

    test('Überschneidung mit anderem Projekt bleibt ein Fehler, nichts '
        'wird zusammengefasst', () async {
      final state = await app([
        WorkSession(id: 'a', start: t(8), end: t(10), projectId: 'p1'),
        WorkSession(id: 'b', start: t(10), end: t(12), projectId: 'p2'),
      ]);
      expect(
          await state.upsertSession(WorkSession(
              id: 'n', start: t(9), end: t(11), projectId: 'p1')),
          contains('Überschneidet sich mit 10:00–12:00'));
      expect(times(state.data), [
        ('a', t(8), t(10)),
        ('b', t(10), t(12)),
      ]);
    });
  });

  group('Sync: resolveOverlaps', () {
    test('beendete Zeiten desselben Projekts werden ein Block', () {
      final d = make([
        WorkSession(id: 'h', start: t(8), end: t(10), projectId: 'p1',
            note: 'Handy'),
        WorkSession(id: 'pc', start: t(9), end: t(12), projectId: 'p1',
            note: 'PC'),
      ]);
      final dropped = <WorkSession>[];
      expect(d.resolveOverlaps(onDropped: dropped.add), isTrue);
      expect(times(d), [('h', t(8), t(12))]);
      expect(d.sessions.single.note, 'Handy\nPC');
      expect(dropped.single.id, 'pc');
      expect(d.resolveOverlaps(), isFalse);
    });

    test('gleiches Ergebnis in jeder Reihenfolge', () {
      List<WorkSession> s() => [
            WorkSession(id: 'x', start: t(8), end: t(10), projectId: 'p1'),
            WorkSession(id: 'y', start: t(8), end: t(11), projectId: 'p1'),
          ];
      for (final order in [s(), s().reversed.toList()]) {
        final d = make(order);
        d.resolveOverlaps();
        expect(times(d), [('x', t(8), t(11))]);
      }
    });

    test('anderes Projekt dazwischen: kein Block, keine Zeit geht verloren',
        () {
      final d = make([
        WorkSession(id: 'a', start: t(8), end: t(10), projectId: 'p1'),
        WorkSession(id: 'b', start: t(9), end: t(11), projectId: 'p2'),
        WorkSession(id: 'c', start: t(9, 30), end: t(12), projectId: 'p1'),
      ]);
      expect(d.resolveOverlaps(), isTrue);
      expect(times(d), [
        ('a', t(8), t(10)),
        ('b', t(10), t(11)),
        ('c', t(11), t(12)),
      ]);

      // Gerät 1: A 8–10, B 10–11; Gerät 2: A 9–12 – B bleibt.
      final two = make([
        WorkSession(id: 'a1', start: t(8), end: t(10), projectId: 'p1'),
        WorkSession(id: 'b', start: t(10), end: t(11), projectId: 'p2'),
        WorkSession(id: 'a2', start: t(9), end: t(12), projectId: 'p1'),
      ]);
      expect(two.resolveOverlaps(), isTrue);
      expect(times(two), [
        ('a1', t(8), t(10)),
        ('b', t(10), t(11)),
        ('a2', t(11), t(12)),
      ]);

      // Läuft auf Gerät 1 inzwischen B: wie bisher, nichts wird verlängert.
      final running = make([
        WorkSession(id: 'a1', start: t(8), end: t(10), projectId: 'p1'),
        WorkSession(id: 'b', start: t(10, 30), projectId: 'p2'),
        WorkSession(id: 'a2', start: t(9), end: t(12), projectId: 'p1'),
      ]);
      running.resolveOverlaps();
      expect(running.running?.id, 'b');
      expect(running.sessions.first.end, t(10));
    });

    test('verschiedene Projekte: wie bisher gekürzt', () {
      final d = make([
        WorkSession(id: 'a', start: t(8), end: t(10), projectId: 'p1'),
        WorkSession(id: 'b', start: t(9), end: t(11), projectId: 'p2'),
      ]);
      expect(d.resolveOverlaps(), isTrue);
      expect(times(d), [('a', t(8), t(10)), ('b', t(10), t(11))]);
    });

    test('ohne Projekte: wie bisher gekürzt', () {
      final d = make([
        WorkSession(id: 'a', start: t(8), end: t(10)),
        WorkSession(id: 'b', start: t(9), end: t(11)),
      ], projects: false);
      expect(d.resolveOverlaps(), isTrue);
      expect(times(d), [('a', t(8), t(10)), ('b', t(10), t(11))]);
    });
  });
}
