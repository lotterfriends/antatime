import 'package:antatime/app_state.dart';
import 'package:antatime/break_insert.dart';
import 'package:antatime/csv_export.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/session_split.dart';
import 'package:antatime/widgets/session_editor.dart';
import 'package:antatime/widgets/time_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  DateTime t(int day, int h, [int m = 0]) => DateTime(2026, 11, day, h, m);
  final now = t(30, 12);
  int at(int h, [int m = 0]) => h * 60 + m;

  /// Wie gespeichert: jeder Abschnitt einzeln gegen die übrigen geprüft.
  void expectValid(List<WorkSession> parts, {List<WorkSession> others = const []}) {
    final data = AppData(
        sessions: [...others, ...parts], absences: [], settings: Settings());
    for (final p in parts) {
      expect(validateSession(data, p, now), isNull, reason: '${p.start}');
    }
  }

  test('Aufteilen: aneinandergrenzend, Notiz am ersten Abschnitt', () {
    final s = WorkSession(
        id: 'a', start: t(2, 8), end: t(2, 12), note: 'Notiz', projectId: null);
    final r = splitSession(
        s, [SplitCut(id: 'b', minute: at(9, 30), projectId: 'p1')], now);
    expect(r.error, isNull);
    final [first, second] = r.parts;
    expect((first.id, first.start, first.end, first.projectId, first.note),
        ('a', t(2, 8), t(2, 9, 30), null, 'Notiz'));
    expect((second.id, second.start, second.end, second.projectId, second.note),
        ('b', t(2, 9, 30), t(2, 12), 'p1', null));
    // Das Original bleibt unverändert.
    expect(s.end, t(2, 12));
    expectValid(r.parts);
    // Keine Lücke → keine Pause, gleiche Arbeitszeit am Tag.
    expect(workedOn(r.parts, t(2, 0), now), const Duration(hours: 4));
  });

  test('Mehrere Abschnitte über Mitternacht, Reihenfolge egal', () {
    final s = WorkSession(id: 'a', start: t(2, 22), end: t(3, 2), projectId: 'p0');
    final r = splitSession(
        s,
        [
          SplitCut(id: 'c', minute: at(0, 30), projectId: 'p2'),
          SplitCut(id: 'b', minute: at(23), projectId: 'p1'),
        ],
        now);
    expect(r.error, isNull);
    expect([for (final p in r.parts) (p.id, p.start, p.end, p.projectId)], [
      ('a', t(2, 22), t(2, 23), 'p0'),
      ('b', t(2, 23), t(3, 0, 30), 'p1'),
      ('c', t(3, 0, 30), t(3, 2), 'p2'),
    ]);
    // Nachbarn am Vor- und Folgetag stören nicht.
    expectValid(r.parts, others: [
      WorkSession(id: 'x', start: t(2, 18), end: t(2, 22)),
      WorkSession(id: 'y', start: t(3, 2), end: t(3, 6)),
    ]);
    expect(workedOn(r.parts, t(2, 0), now), const Duration(hours: 2));
    expect(workedOn(r.parts, t(3, 0), now), const Duration(hours: 2));
  });

  test('Laufende Arbeitszeit: der letzte Abschnitt läuft weiter', () {
    final s = WorkSession(id: 'a', start: t(30, 8));
    final r = splitSession(
        s, [SplitCut(id: 'b', minute: at(10), projectId: 'p1')], now);
    expect(r.error, isNull);
    expect(r.parts.first.end, t(30, 10));
    expect(r.parts.last.isRunning, isTrue);
    expect(
        splitSession(s, [SplitCut(id: 'b', minute: at(12, 30))], now).error,
        contains('nicht in der Arbeitszeit'));
  });

  test('Uhrzeiten außerhalb oder doppelt', () {
    final s = WorkSession(id: 'a', start: t(2, 8), end: t(2, 12));
    for (final m in [at(7), at(8), at(12), at(13)]) {
      expect(splitSession(s, [SplitCut(id: 'b', minute: m)], now).error,
          contains('nicht in der Arbeitszeit'),
          reason: '$m');
    }
    expect(
        splitSession(s, [
          SplitCut(id: 'b', minute: at(10)),
          SplitCut(id: 'c', minute: at(10)),
        ], now).error,
        contains('Zwei Abschnitte beginnen um 10:00'));
    expect(splitSession(s, [], now).parts, [s]);
  });

  test('Über 24 Stunden und Uhrzeit in der Zeitumstellung', () {
    // Seit gestern früh offen: 10:00 träfe nur den gestrigen Tag.
    final stale = WorkSession(id: 'a', start: t(29, 8));
    expect(splitSession(stale, [SplitCut(id: 'b', minute: at(10))], now).error,
        contains('über 24 Stunden'));
    // Nacht der Sommerzeit-Umstellung (nur prüfbar, wo es sie gibt).
    final gap = DateTime(2027, 3, 28, 2, 30);
    if (gap.hour == 2) return;
    final night = WorkSession(
        id: 'a', start: DateTime(2027, 3, 27, 22), end: DateTime(2027, 3, 28, 6));
    expect(
        splitSession(night, [SplitCut(id: 'b', minute: at(2, 30))],
                DateTime(2027, 3, 28, 12))
            .error,
        contains('Zeitumstellung'));
    expect(
        splitSession(night, [SplitCut(id: 'b', minute: at(3, 30))],
                DateTime(2027, 3, 28, 12))
            .error,
        isNull);
  });

  test('App: laufende Arbeitszeit aufteilen – der letzte Abschnitt läuft',
      () async {
    final repo = Repository();
    final state = AppState(repo, await repo.load());
    addTearDown(state.dispose);
    final started = DateTime.now().subtract(const Duration(hours: 2));
    final original = WorkSession(id: 'r', start: started, projectId: 'p1');
    await state.importData(AppData(
      sessions: [original.copy()],
      absences: [],
      settings: Settings(projectBooking: true),
      projects: [
        Project(id: 'p1', name: 'Kunde A'),
        Project(id: 'p2', name: 'Intern'),
      ],
    ));
    final cut = started.add(const Duration(hours: 1));
    final r = splitSession(
        original.copy(),
        [SplitCut(id: 'b', minute: cut.hour * 60 + cut.minute, projectId: 'p2')],
        DateTime.now());
    expect(r.error, isNull);
    expect(
        await state.upsertSession(r.parts.first,
            original: original, more: r.parts.sublist(1)),
        isNull);
    final loaded = await Repository().load();
    expect([for (final s in loaded.sessions) (s.id, s.isRunning, s.projectId)],
        [('r', false, 'p1'), ('b', true, 'p2')]);
    expect(loaded.running!.id, 'b');
    expect(loaded.sessions.first.end, loaded.sessions.last.start);
  });

  test('App: Aufteilen speichert alle Abschnitte oder keinen', () async {
    await initializeDateFormatting('de_DE');
    final repo = Repository();
    final state = AppState(repo, await repo.load());
    addTearDown(state.dispose);
    final original =
        WorkSession(id: 'a', start: t(2, 8), end: t(2, 12), note: 'Notiz');
    await state.importData(AppData(
      sessions: [
        original.copy(),
        WorkSession(id: 'n', start: t(2, 13), end: t(2, 14)),
      ],
      absences: [],
      settings: Settings(projectBooking: true, startDate: t(1, 0)),
      projects: [
        Project(id: 'p1', name: 'Kunde A'),
        Project(id: 'p2', name: 'Intern'),
      ],
    ));

    // Ein Abschnitt überschneidet sich: nichts wird gespeichert.
    final bad = splitSession(
        original.copy()..end = t(2, 13, 30),
        [SplitCut(id: 'b', minute: at(9, 30), projectId: 'p2')],
        now);
    expect(
        await state.upsertSession(bad.parts.first,
            original: original, more: bad.parts.sublist(1)),
        contains('Überschneidet sich mit 13:00–14:00'));
    expect([for (final s in state.data.sessions) (s.id, s.end)],
        [('a', t(2, 12)), ('n', t(2, 14))]);

    final r = splitSession(
        original.copy()..projectId = 'p1',
        [SplitCut(id: 'b', minute: at(9, 30), projectId: 'p2')],
        now);
    expect(
        await state.upsertSession(r.parts.first,
            original: original, more: r.parts.sublist(1)),
        isNull);
    // Nach dem Neuladen noch da.
    final loaded = await Repository().load();
    expect(
        [for (final s in loaded.sessions) (s.id, s.start, s.end, s.projectId)],
        [
          ('a', t(2, 8), t(2, 9, 30), 'p1'),
          ('b', t(2, 9, 30), t(2, 12), 'p2'),
          ('n', t(2, 13), t(2, 14), null),
        ]);
    // CSV: Stunden je Projekt, die Notiz nur einmal.
    final lines = exportCsv(loaded, t(2, 0), t(2, 0), now: now).split('\r\n');
    expect(lines[1], endsWith(';Notiz;Kunde A 1,50 | Intern 2,50 | Allgemein 1,00'));
  });

  testWidgets('Editor: „Aufteilen“ nur mit Projekten, bucht je Abschnitt',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late AppState state;
    final start = DateTime.now().subtract(const Duration(days: 1));
    final day = DateTime(start.year, start.month, start.day);
    final session = WorkSession(
        id: 'a',
        start: day.add(const Duration(hours: 8)),
        end: day.add(const Duration(hours: 12)),
        note: 'Notiz');
    await tester.runAsync(() async {
      await initializeDateFormatting('de_DE');
      final repo = Repository();
      state = AppState(repo, await repo.load());
      await state.importData(AppData(
        sessions: [session.copy()],
        absences: [],
        settings: Settings(projectBooking: false, startDate: day),
        projects: [
          Project(id: 'p1', name: 'Kunde A'),
          Project(id: 'p2', name: 'Intern'),
        ],
      ));
    });
    addTearDown(state.dispose);

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        // Uhrzeiten wie in der App (deutsch) statt „10:00 AM“.
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showSessionEditor(context,
                  session: state.data.sessions.single.copy()),
              child: const Text('öffnen'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    expect(find.text('Aufteilen'), findsNothing);
    Navigator.of(tester.element(find.text('Arbeitszeit bearbeiten'))).pop();
    await tester.pumpAndSettle();

    await tester.runAsync(
        () => state.updateSettings((s) => s.projectBooking = true));
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aufteilen'));
    await tester.pumpAndSettle();
    // Vorschlag: Mitte der Arbeitszeit.
    expect(find.text('10:00'), findsOneWidget);
    expect(find.text('Projekt ab 08:00'), findsOneWidget);
    expect(find.text('Weiterer Abschnitt'), findsOneWidget);

    // Zweiter Abschnitt auf „Intern“.
    await tester.tap(find.text('Allgemein').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Intern').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Speichern'));
    // Speichern läuft über echte Futures (Repository).
    for (var i = 0;
        i < 50 && find.text('Arbeitszeit bearbeiten').evaluate().isNotEmpty;
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Arbeitszeit bearbeiten'), findsNothing);
    final [first, second] = state.data.sessions;
    expect((first.id, first.start.hour, first.end!.hour, first.projectId,
        first.note), ('a', 8, 10, null, 'Notiz'));
    expect((second.start.hour, second.end!.hour, second.projectId, second.note),
        (10, 12, 'p2', null));

    // Abschnitte bleiben zeitlich geordnet, der nächste Vorschlag teilt den
    // letzten; ist der zu kurz, gibt es einen Hinweis statt eines Abschnitts.
    await tester.runAsync(() => state.deleteSession(second.id));
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aufteilen'));
    await tester.pumpAndSettle();
    expect(find.text('09:00'), findsOneWidget);
    await tester.tap(find.text('Weiterer Abschnitt'));
    await tester.pumpAndSettle();
    expect(find.text('09:30'), findsOneWidget);
    // Ersten Abschnitt per Tastatureingabe hinter den zweiten legen.
    await tester.tap(find.text('09:00'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final fields = find.descendant(
        of: find.byType(Dialog), matching: find.byType(TextFormField));
    await tester.enterText(fields.at(0), '09');
    await tester.enterText(fields.at(1), '59');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final times = [
      for (final w in tester.widgetList<TimeField>(find.byType(TimeField)))
        w.value
    ];
    expect(times, ['08:00', '10:00', '09:30', '09:59']);
    await tester.tap(find.text('Weiterer Abschnitt'));
    await tester.pumpAndSettle();
    expect(find.text('Der letzte Abschnitt ist zu kurz zum Aufteilen.'),
        findsOneWidget);
    expect(find.byType(TimeField), findsNWidgets(4));
  });
}
