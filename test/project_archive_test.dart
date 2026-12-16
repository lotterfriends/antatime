import 'dart:convert';

import 'package:antatime/app_state.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/screens/projects_screen.dart';
import 'package:antatime/sync/sync_records.dart';
import 'package:antatime/widgets/project_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

AppData _data() => AppData(
      sessions: [],
      absences: [],
      settings: Settings(
          startDate: DateTime(2026, 1, 1),
          projectBooking: true,
          archivedProjects: ['p2']),
      projects: [
        for (var i = 1; i <= 3; i++) Project(id: 'p$i', name: 'Projekt $i'),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('Einstellung: nur gespeichert, wenn gesetzt; Ungültiges übergangen', () {
    expect(Settings().toJson().containsKey('archivedProjects'), isFalse);
    final s = Settings.fromJson({
      'archivedProjects': ['b', 1, '', 'a', 'b'],
    });
    // Kanonisch (sortiert, ohne Doppelte), damit der Sync-Vergleich stabil
    // ist.
    expect(s.archivedProjects, ['a', 'b']);
    expect(s.toJson()['archivedProjects'], ['a', 'b']);
  });

  test('Archiviert: nicht mehr zur Wahl, aber weiter mit Namen', () {
    final d = _data();
    expect(d.isArchived('p2'), isTrue);
    expect(d.isArchived(null), isFalse);
    expect(d.activeProjects.map((p) => p.id), ['p1', 'p3']);
    expect(d.archivedProjectList.map((p) => p.id), ['p2']);
    // Eine schon darauf gebuchte Arbeitszeit behält es in ihrer Auswahl.
    expect(d.selectableProjects().map((p) => p.id), ['p1', 'p3']);
    expect(d.selectableProjects(keep: 'p2').map((p) => p.id),
        ['p1', 'p2', 'p3']);
    // An alten Arbeitszeiten bleibt es das Projekt (nicht das
    // Standardprojekt).
    expect(d.projectName('p2'), 'Projekt 2');
    expect(d.projectById('p2'), isNotNull);
    expect(d.activeProjectById('p2'), isNull);
    expect(d.activeProjectById('p1')?.id, 'p1');
  });

  test('Start ohne Auswahl bucht nicht auf ein archiviertes Projekt', () {
    // Montag, 2.11.2026.
    final now = DateTime(2026, 11, 2, 13);
    final d = _data()..settings.weekdayProjects = {1: 'p2'};
    expect(d.dayProjectId(now), isNull);
    d.settings.weekdayProjects = {1: 'p3'};
    expect(d.dayProjectId(now), 'p3');

    // Nach der Pause: Das letzte Projekt ist archiviert – Standardprojekt.
    d.sessions.add(WorkSession(
        id: 'a',
        start: DateTime(2026, 11, 2, 8),
        end: DateTime(2026, 11, 2, 12),
        projectId: 'p2'));
    expect(d.autoProjectId(now, stoppedToday: false), isNull);
    expect(d.resumeProjectId(now), isNull);
    d.settings.archivedProjects = [];
    expect(d.autoProjectId(now, stoppedToday: false), 'p2');
  });

  test('Automatische Farbe: archivierte geben ihre Farbe frei', () {
    final d = _data()
      ..settings.projectColors = true
      ..settings.projectColorMap = {'p1': 1, 'p2': 0, 'p3': 2};
    expect(d.nextProjectColor(), 0);
    d.settings.archivedProjects = [];
    expect(d.nextProjectColor(), 3);
  });

  test('Sync und Export: Archiv als Einstellung, Projekt unverändert', () {
    final d = _data();
    final records = recordsOf(d);
    expect(records['c:archivedProjects'], '["p2"]');
    // Das Projekt selbst bleibt im bisherigen Format (ältere Versionen).
    expect(jsonDecode(records['p:p2']!), {'id': 'p2', 'name': 'Projekt 2'});
    expect(SyncState.schema, greaterThanOrEqualTo(6));

    final other = _data()..settings.archivedProjects = [];
    applyRecord(other, 'c:archivedProjects', ['p2']);
    expect(other.isArchived('p2'), isTrue);
    expect(recordsOf(other), records);
    applyRecord(other, 'c:archivedProjects', null, deleted: true);
    expect(other.isArchived('p2'), isFalse);

    final back = Repository.importJson(Repository.exportJson(d));
    expect(back.settings.archivedProjects, ['p2']);
  });

  test('App: Archivieren und Zurückholen', () async {
    final repo = Repository();
    final state = AppState(repo, await repo.load());
    addTearDown(state.dispose);
    await state.updateSettings((s) => s.projectBooking = true);
    for (final (id, name) in [('p1', 'Eins'), ('p2', 'Zwei'), ('p3', 'Drei')]) {
      await state.upsertProject(Project(id: id, name: name));
    }
    await state.updateSettings((s) => s.weekdayProjects = {1: 'p2', 2: 'p1'});
    List<String> active() => [for (final p in state.data.activeProjects) p.id];

    await state.setProjectArchived('p2', true);
    expect(active(), ['p1', 'p3']);
    expect((await repo.load()).settings.archivedProjects, ['p2']);
    // Als Standardprojekt eines Wochentags wirkt es nicht mehr, bleibt
    // aber eingetragen – für das Zurückholen.
    expect(state.data.settings.weekdayProjects, {1: 'p2', 2: 'p1'});
    final monday = DateTime(2026, 12, 14, 8);
    expect(state.data.dayProjectId(monday), isNull);
    await state.setProjectArchived('p2', false);
    expect(state.data.dayProjectId(monday), 'p2');
    await state.setProjectArchived('p2', true);
    // Archivierte IDs, deren Projekt hier (noch) nicht angekommen ist,
    // bleiben stehen: Ein anderes Gerät hat sie archiviert.
    await state.updateSettings((s) => s.archivedProjects = ['p2', 'fern']);
    await state.setProjectArchived('p3', true);
    expect(state.data.settings.archivedProjects, ['fern', 'p2', 'p3']);
    await state.setProjectArchived('p3', false);
    expect(state.data.settings.archivedProjects, ['fern', 'p2']);
    await state.updateSettings((s) => s.archivedProjects = ['p2']);
    // Unbekannte Projekte und Wiederholungen ändern nichts.
    await state.setProjectArchived('p2', true);
    await state.setProjectArchived('gibt es nicht', true);
    expect(state.data.settings.archivedProjects, ['p2']);

    // Sortieren bezieht sich auf die nicht archivierten; das archivierte
    // behält seinen Platz für später.
    await state.moveProject(1, 0);
    expect(active(), ['p3', 'p1']);

    // Ein Start darin landet im Standardprojekt, ein Wechsel ebenso.
    await state.toggle(to: true, projectId: 'p2', chooseProject: true);
    expect(state.data.running!.projectId, isNull);
    await state.switchProject('p1');
    expect(state.data.running!.projectId, 'p1');
    await state.switchProject('p2');
    expect(state.data.running!.projectId, isNull);
    await state.toggle(to: false);

    await state.setProjectArchived('p2', false);
    expect(state.data.settings.archivedProjects, isEmpty);
    expect(active(), containsAll(['p1', 'p2', 'p3']));

    // Gelöschte Projekte verschwinden aus der Liste.
    await state.setProjectArchived('p1', true);
    await state.deleteProject('p1');
    expect(state.data.settings.archivedProjects, isEmpty);
    await state.setProjectArchived('p3', true);
    expect(state.data.settings.archivedProjects, ['p3']);
  });

  testWidgets('Projekte verwalten: archivieren, rückgängig, zurückholen',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late AppState state;
    await tester.runAsync(() async {
      final repo = Repository();
      final data = await repo.load();
      data.settings.projectBooking = true;
      data.projects
        ..add(Project(id: 'p1', name: 'Kunde A'))
        ..add(Project(id: 'p2', name: 'Angebot'));
      await repo.saveAll(data);
      state = AppState(repo, await repo.load());
    });
    addTearDown(state.dispose);
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state, child: const MaterialApp(home: ProjectsScreen())));
    /// Wartet auf das Speichern und darauf, dass die Meldung danach ganz
    /// eingeblendet ist (sie bleibt 8 s – `pumpAndSettle` reicht nicht).
    Future<void> settle() async {
      for (var i = 0; i < 2; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    /// Wählt [action] im Menü der Zeile von [project].
    Future<void> menu(String project, String action) async {
      await tester.tap(find.byTooltip('Aktionen für „$project“'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      await settle();
    }

    expect(find.textContaining('Archiviert'), findsNothing);

    await menu('Kunde A', 'Archivieren');
    expect(state.data.archivedProjectList.single.id, 'p1');
    // Eingeklappt: nur die Überschrift mit Anzahl.
    expect(find.text('Archiviert (1)'), findsOneWidget);
    expect(find.text('Kunde A'), findsNothing);

    // „Rückgängig“ in der Meldung holt es zurück.
    await tester.tap(find.text('Rückgängig'));
    await settle();
    expect(state.data.isArchived('p1'), isFalse);
    expect(find.textContaining('Archiviert'), findsNothing);

    await menu('Kunde A', 'Archivieren');
    await tester.tap(find.text('Archiviert (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Kunde A'), findsOneWidget);
    await menu('Kunde A', 'Zurückholen');
    expect(state.data.archivedProjectList, isEmpty);
  });

  testWidgets('Auswahl: archivierte fehlen – außer dem gebuchten',
      (tester) async {
    final d = _data();
    Future<void> open(String? current) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                pickProject(context, d, title: 'Projekt', current: current),
            child: const Text('öffnen'),
          ),
        ),
      ));
      await tester.tap(find.text('öffnen'));
      await tester.pumpAndSettle();
    }

    await open(null);
    expect(find.text('Projekt 1'), findsOneWidget);
    expect(find.text('Projekt 2'), findsNothing);
    expect(find.text('Projekt 3'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await open('p2');
    expect(find.text('Projekt 2'), findsOneWidget);
  });
}
