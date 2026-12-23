import 'dart:convert';

import 'package:antatime/app_state.dart';
import 'package:antatime/models.dart';
import 'package:antatime/pdf_report.dart';
import 'package:antatime/project_report.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/screens/projects_screen.dart';
import 'package:antatime/sync/sync_records.dart';
import 'package:antatime/widgets/project_color.dart';
import 'package:antatime/widgets/project_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Vier Projekte; „Kunde A“ fasst p1, p2 und p4 zusammen, p3 ist ohne
/// Gruppe.
AppData _data() => AppData(
      sessions: [],
      absences: [],
      settings: Settings(
        startDate: DateTime(2026, 1, 1),
        projectBooking: true,
        projectColors: true,
        projectGrouping: true,
        projectColorMap: {'p1': 4, 'p3': 1},
        projectGroups: [
          ProjectGroup(
              id: 'g1', name: 'Kunde A', color: 2, projects: ['p2', 'p1', 'p4']),
          ProjectGroup(id: 'g2', name: 'Leer'),
        ],
      ),
      projects: [
        for (var i = 1; i <= 4; i++) Project(id: 'p$i', name: 'Projekt $i'),
      ],
    );

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return ((la > lb ? la : lb) + 0.05) / ((la > lb ? lb : la) + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('Einstellung: nur gespeichert, wenn gesetzt; Ungültiges übergangen', () {
    expect(Settings().toJson().containsKey('projectGroups'), isFalse);
    final s = Settings.fromJson({
      'projectGroups': [
        {'id': 'a', 'name': 'A', 'color': 99, 'projects': ['x', 1, '', 'y', 'x']},
        'kaputt',
        {'id': '', 'name': 'ohne ID'},
        {'id': 'a', 'name': 'doppelt'},
        // Ein Projekt gehört nur zu einer Gruppe – der ersten.
        {'id': 'b', 'name': 'B', 'color': 3, 'projects': ['y', 'z']},
      ],
    });
    expect(s.projectGroups.map((g) => g.id), ['a', 'b']);
    expect(s.projectGroups[0].color, isNull);
    expect(s.projectGroups[0].projects, ['x', 'y']);
    expect(s.projectGroups[1].color, 3);
    expect(s.projectGroups[1].projects, ['z']);
    expect(Settings.fromJson(s.toJson()).toJson(), s.toJson());
  });

  test('Gliederung: erst ohne Gruppe, dann je Gruppe', () {
    final d = _data();
    expect(d.groupOf('p1')?.id, 'g1');
    expect(d.groupOf('p3'), isNull);
    expect(d.groupOf(null), isNull);
    expect(d.groupOf('gelöscht'), isNull);

    String show(List<({ProjectGroup? group, List<Project> projects})> s) => [
          for (final x in s)
            '${x.group?.name ?? '-'}:${x.projects.map((p) => p.id).join(',')}',
        ].join(' ');
    // In der Reihenfolge der Projektliste, nicht der Mitgliedschaft.
    expect(show(d.projectSections()), '-:p3 Kunde A:p1,p2,p4');
    expect(show(d.projectSections(empty: true)),
        '-:p3 Kunde A:p1,p2,p4 Leer:');
    expect(d.selectableProjects().map((p) => p.id), ['p3', 'p1', 'p2', 'p4']);

    d.settings.archivedProjects = ['p2', 'p3'];
    expect(show(d.projectSections()), 'Kunde A:p1,p4');
    expect(show(d.projectSections(keep: 'p2')), 'Kunde A:p1,p2,p4');
    expect(show(d.projectSections(archived: true)), '-:p3 Kunde A:p2');
  });

  test('Farben: Gruppe gibt den Farbton, Projekte die Schattierung', () {
    final d = _data();
    // Alle in der Gruppe tragen deren Farbe – die eigene ruht.
    for (final id in ['p1', 'p2', 'p4']) {
      expect(d.projectColorIndex(id), 2);
    }
    // Schattierung nach dem Platz in der Gruppe (p2, p1, p4).
    expect([for (final id in ['p2', 'p1', 'p4']) d.projectShade(id)],
        [0, 1, 2]);
    expect(d.projectColorIndex('p3'), 1);
    expect(d.projectShade('p3'), 0);
    expect(d.projectShade(null), 0);

    final theme = ThemeData();
    final colors = {
      for (final id in ['p1', 'p2', 'p4']) projectColor(theme, d, id),
    };
    expect(colors, hasLength(3));
    expect(projectColor(theme, d, 'p2'), groupColor(theme, d, d.groupById('g1')!));

    // Neu vergeben wird, was Gruppen und Projekte ohne Gruppe am wenigsten
    // belegen: 1 (p3) und 2 (Kunde A) sind besetzt, die 4 von p1 ruht.
    expect(d.nextProjectColor(), 0);
    d.settings.projectColorMap['p3'] = 0;
    expect(d.nextProjectColor(), 1);
    // Die Gruppe ohne Farbe bekommt eine.
    expect(d.groupById('g2')!.color, isNull);
    expect(d.assignProjectColors(), isTrue);
    expect(d.groupById('g2')!.color, 1);
  });

  test('Schattierungen: unterscheidbar und mit genug Kontrast', () {
    for (final brightness in Brightness.values) {
      final scheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFF00796B), brightness: brightness);
      for (var i = 0; i < projectColorCount; i++) {
        final shades = [
          for (var s = 0; s < projectShadeCount; s++)
            projectPaletteColor(i, brightness, s),
        ];
        expect(shades.toSet(), hasLength(projectShadeCount));
        for (final c in shades) {
          expect(_contrast(c, scheme.surface), greaterThan(3));
          expect(_contrast(c, scheme.surfaceContainerHigh), greaterThan(3));
        }
      }
    }
  });

  test('Sync und Export: Gruppen als Einstellung', () {
    final d = _data();
    final records = recordsOf(d);
    expect(jsonDecode(records['c:projectGroups']!), [
      {'id': 'g1', 'name': 'Kunde A', 'color': 2, 'projects': ['p2', 'p1', 'p4']},
      {'id': 'g2', 'name': 'Leer', 'projects': []},
    ]);
    // Das Projekt selbst bleibt im bisherigen Format (ältere Versionen).
    expect(jsonDecode(records['p:p1']!), {'id': 'p1', 'name': 'Projekt 1'});
    expect(SyncState.schema, greaterThanOrEqualTo(7));

    final other = _data()..settings.projectGroups = [];
    applyRecord(other, 'c:projectGroups', jsonDecode(records['c:projectGroups']!));
    expect(other.groupOf('p4')?.name, 'Kunde A');
    expect(recordsOf(other), records);
    applyRecord(other, 'c:projectGroups', null, deleted: true);
    expect(other.settings.projectGroups, isEmpty);

    final back = Repository.importJson(Repository.exportJson(d));
    expect(back.groupOf('p1')?.id, 'g1');
  });

  test('App: Gruppen anlegen, zuordnen, auflösen', () async {
    final repo = Repository();
    final state = AppState(repo, await repo.load());
    addTearDown(state.dispose);
    await state.updateSettings((s) => s.projectBooking = true);
    await state.setProjectColors(true);
    await state.setProjectGrouping(true);
    for (final (id, name) in [('p1', 'Eins'), ('p2', 'Zwei'), ('p3', 'Drei')]) {
      await state.upsertProject(Project(id: id, name: name));
    }
    AppData d() => state.data;
    expect([for (final p in d().projects) d().projectColorIndex(p.id)],
        [0, 1, 2]);

    expect(await state.upsertGroup(ProjectGroup(id: 'g1', name: ' ')),
        isNotNull);
    expect(await state.upsertGroup(ProjectGroup(id: 'g1', name: 'Kunde A')),
        isNull);
    expect(await state.upsertGroup(ProjectGroup(id: 'g2', name: 'kunde a')),
        isNotNull);
    // Neue Gruppe: automatisch die nächste freie Farbe.
    expect(d().groupById('g1')!.color, 3);

    await state.setProjectGroup('p1', 'g1');
    await state.setProjectGroup('p3', 'g1');
    expect(d().groupById('g1')!.projects, ['p1', 'p3']);
    expect(d().projectColorIndex('p3'), 3);
    expect(d().projectShade('p3'), 1);
    expect((await repo.load()).groupOf('p3')?.id, 'g1');

    // Sortieren innerhalb des Abschnitts der Gruppe.
    final section =
        d().projectSections().firstWhere((s) => s.group?.id == 'g1');
    expect(section.projects.map((p) => p.id), ['p1', 'p3']);
    await state.moveProject(1, 0, within: section.projects);
    expect(
        d()
            .projectSections()
            .firstWhere((s) => s.group?.id == 'g1')
            .projects
            .map((p) => p.id),
        ['p3', 'p1']);
    // Die Schattierung bleibt beim Projekt.
    expect(d().projectShade('p3'), 1);

    // Ziehen: in die Gruppe an einen Platz, heraus und wieder zurück.
    List<String> ids(String? group) => [
          for (final s in d().projectSections(empty: true))
            if (s.group?.id == group) ...s.projects.map((p) => p.id),
        ];
    await state.moveProjectTo('p2', groupId: 'g1', before: 'p1');
    expect(ids('g1'), ['p3', 'p2', 'p1']);
    expect(ids(null), isEmpty);
    expect(d().projectShade('p2'), 2);
    expect((await repo.load()).groupOf('p2')?.id, 'g1');
    await state.moveProjectTo('p2', groupId: 'g1');
    expect(ids('g1'), ['p3', 'p1', 'p2']);
    expect(d().projectShade('p2'), 2);
    await state.moveProjectTo('p2', groupId: null);
    expect(ids('g1'), ['p3', 'p1']);
    expect(ids(null), ['p2']);
    expect(d().projectColorIndex('p2'), 1);
    await state.moveProjectTo('gibt es nicht', groupId: 'g1');
    expect(ids('g1'), ['p3', 'p1']);

    // Umbenennen und umfärben; wechseln in eine andere Gruppe und heraus.
    await state.upsertGroup(ProjectGroup(id: 'g1', name: 'Kunde B'), color: 5);
    expect(d().groupById('g1')!.name, 'Kunde B');
    expect(d().projectColorIndex('p1'), 5);
    await state.upsertGroup(ProjectGroup(id: 'g2', name: 'Intern'));
    await state.setProjectGroup('p1', 'g2');
    expect(d().groupOf('p1')?.id, 'g2');
    expect(d().groupById('g1')!.projects, ['p3']);
    // Verlässt ein Projekt die Gruppe, behalten die übrigen ihre
    // Schattierung – auch nach dem Speichern; ein neues füllt die Lücke.
    expect(d().projectShade('p3'), 1);
    expect((await repo.load()).projectShade('p3'), 1);
    expect(d().nextShade(d().groupById('g1')!), 0);
    await state.setProjectGroup('p1', null);
    expect(d().groupOf('p1'), isNull);
    expect(d().projectColorIndex('p1'), 0);

    // Ausgeschaltet wirken die Gruppen nirgends, bleiben aber gespeichert.
    await state.setProjectGroup('p2', 'g2');
    await state.setProjectGrouping(false);
    expect(d().groups, isEmpty);
    expect(d().groupOf('p2'), isNull);
    expect(d().projectSections().single.group, isNull);
    expect(d().projectColorIndex('p2'), 1);
    expect(d().settings.projectGroups, hasLength(2));
    // Sortieren bei ausgeschalteten Gruppen lässt die Zuordnung stehen.
    await state.moveProjectTo('p2', groupId: null, before: 'p1');
    expect(d().settings.projectGroups.last.projects, contains('p2'));
    await state.setProjectGrouping(true);
    expect(d().groupOf('p2')?.id, 'g2');

    // Auflösen: Die Projekte bleiben, mit ihrer eigenen Farbe.
    await state.deleteGroup('g1');
    expect(d().groupById('g1'), isNull);
    expect(d().projectById('p3'), isNotNull);
    expect(d().projectColorIndex('p3'), 2);
  });

  test('Projektbericht: je Projekt, je Gruppe und für alle', () async {
    await initializeDateFormatting('de_DE');
    DateTime at(int day, int h, [int m = 0]) => DateTime(2026, 11, day, h, m);
    final d = _data();
    d.sessions.addAll([
      WorkSession(id: 'a', start: at(2, 8), end: at(2, 10), projectId: 'p1',
          note: 'Konzept'),
      WorkSession(id: 'b', start: at(2, 10), end: at(2, 12), projectId: 'p3'),
      WorkSession(id: 'c', start: at(3, 9), end: at(3, 10, 30), projectId: 'p2'),
      WorkSession(id: 'd', start: at(3, 13), end: at(3, 14)),
      // Anderer Monat: zählt nicht.
      WorkSession(
          id: 'e',
          start: DateTime(2026, 12, 1, 8),
          end: DateTime(2026, 12, 1, 9),
          projectId: 'p1'),
    ]);
    final month = DateTime(2026, 11);
    final now = DateTime(2026, 12, 10);
    ProjectReport report(ProjectReportScope s) =>
        buildProjectReport(d, month, s, now: now);
    Duration h(int hours, [int m = 0]) => Duration(hours: hours, minutes: m);

    final one = report(const ProjectReportScope.project('p1'));
    expect(one.title, 'Projekt: Projekt 1');
    expect(one.rows, hasLength(1));
    expect(one.rows.single.note, 'Konzept');
    expect(one.total, h(2));
    expect(projectReportFileName(one),
        'antatime-projektbericht-2026-11-projekt-1.pdf');

    final standard = report(const ProjectReportScope.project(null));
    expect(standard.title, 'Projekt: $fallbackProjectName');
    expect(standard.total, h(1));

    final group = report(const ProjectReportScope.group('g1'));
    expect(group.title, 'Gruppe: Kunde A');
    expect(group.rows.map((r) => r.project), ['Projekt 1', 'Projekt 2']);
    expect(group.byProject, {'Projekt 1': h(2), 'Projekt 2': h(1, 30)});
    expect(group.total, h(3, 30));
    expect(group.byGroup, isEmpty);
    expect(projectReportFileName(group),
        'antatime-projektbericht-2026-11-kunde-a.pdf');

    final all = report(const ProjectReportScope.all());
    expect(all.title, 'Alle Projekte');
    expect(all.rows, hasLength(4));
    expect(all.total, h(6, 30));
    expect(all.byGroup,
        {'Kunde A': h(3, 30), ProjectReport.noGroupLabel: h(3)});
    expect(projectReportFileName(all), 'antatime-projektbericht-2026-11.pdf');
    // Passt zu den Stunden je Projekt im Monatsbericht.
    expect(all.byProject, buildMonthReport(d, month, now: now).projects);
    expect(all.complete, isTrue);

    // Das PDF lässt sich erzeugen – auch leer.
    for (final r in [all, group, one, report(const ProjectReportScope.group('g2'))]) {
      final bytes = await renderProjectReport(r,
          regular: pw.Font.helvetica(),
          bold: pw.Font.helveticaBold(),
          name: 'Test',
          created: now);
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    }
  });

  testWidgets('Projekte verwalten: Abschnitte, Gruppe anlegen und wählen',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late AppState state;
    await tester.runAsync(() async {
      final repo = Repository();
      final data = await repo.load();
      data.settings.projectBooking = true;
      data.projects
        ..add(Project(id: 'p1', name: 'Webshop'))
        ..add(Project(id: 'p2', name: 'Angebot'));
      await repo.saveAll(data);
      state = AppState(repo, await repo.load());
    });
    addTearDown(state.dispose);
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state, child: const MaterialApp(home: ProjectsScreen())));
    Future<void> settle() async {
      await tester.runAsync(() => Future.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }

    // Ohne Gruppen fragt der Dialog nicht nach einer, und anlegen lässt
    // sich keine.
    expect(find.byTooltip('Neue Gruppe'), findsNothing);
    await tester.tap(find.text('Webshop'));
    await tester.pumpAndSettle();
    expect(find.text('Gruppe'), findsNothing);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();

    // Einschalten im Reiter „Optionen“.
    await tester.tap(find.text('Optionen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Projektgruppen'));
    await settle();
    expect(state.data.settings.projectGrouping, isTrue);
    await tester.tap(find.text('Projekte').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Neue Gruppe'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Kunde A');
    await tester.tap(find.text('Speichern'));
    await settle();
    expect(state.data.settings.projectGroups.single.name, 'Kunde A');
    expect(find.text('Kunde A'), findsOneWidget);
    expect(find.textContaining('Noch leer'), findsOneWidget);

    // Projekt bearbeiten: Gruppe wählen.
    await tester.tap(find.text('Webshop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keine Gruppe'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kunde A').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await settle();
    expect(state.data.groupOf('p1')?.name, 'Kunde A');
    expect(find.textContaining('Noch leer'), findsNothing);
    // „Webshop“ steht jetzt unter der Gruppe, „Angebot“ darüber.
    final y = [
      for (final t in ['Angebot', 'Kunde A', 'Webshop'])
        tester.getCenter(find.text(t)).dy,
    ];
    expect(y[0] < y[1] && y[1] < y[2], isTrue);

    // Gruppe auflösen: Das Projekt bleibt.
    await tester.tap(find.byTooltip('Gruppe „Kunde A“'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gruppe auflösen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auflösen'));
    await settle();
    expect(state.data.settings.projectGroups, isEmpty);
    expect(find.text('Webshop'), findsOneWidget);

    // Die Optionen liegen im zweiten Reiter.
    await tester.tap(find.text('Optionen'));
    await tester.pumpAndSettle();
    expect(find.text('Projektfarben'), findsOneWidget);
    expect(find.text('Standardprojekt je Wochentag'), findsOneWidget);
    expect(find.text('Projekt'), findsNothing);
  });

  testWidgets('Umbenennen ändert die Farbe nicht', (tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late AppState state;
    await tester.runAsync(() async {
      final repo = Repository();
      final data = await repo.load();
      // Farben an, aber ohne gespeicherte Farbe (z. B. von einem anderen
      // Gerät angekommen): Angezeigt wird die Ersatzfarbe.
      data.settings
        ..projectBooking = true
        ..projectColors = true
        ..projectGrouping = true
        ..projectGroups = [ProjectGroup(id: 'g1', name: 'Kunde A')];
      data.projects.add(Project(id: 'p1', name: 'Webshop'));
      await repo.saveAll(data);
      state = AppState(repo, await repo.load());
    });
    addTearDown(state.dispose);
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state, child: const MaterialApp(home: ProjectsScreen())));
    Future<void> settle() async {
      await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
    }

    final color = state.data.projectColorIndex('p1');
    final groupColor = state.data.groupColorIndex(state.data.groupById('g1')!);
    await tester.tap(find.text('Webshop'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Shop');
    await tester.tap(find.text('Speichern'));
    await settle();
    expect(state.data.projectName('p1'), 'Shop');
    expect(state.data.projectColorIndex('p1'), color);

    await tester.tap(find.byTooltip('Gruppe „Kunde A“'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gruppe bearbeiten'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Kunde B');
    await tester.tap(find.text('Speichern'));
    await settle();
    final g = state.data.groupById('g1')!;
    expect(g.name, 'Kunde B');
    expect(state.data.groupColorIndex(g), groupColor);

    // Die Farbkreise lassen sich auch per Bildschirmleser wählen.
    final handle = tester.ensureSemantics();
    await tester.tap(find.text('Shop'));
    await tester.pumpAndSettle();
    expect(
        tester.getSemantics(find.bySemanticsLabel(projectColorNames[4])),
        isSemantics(isButton: true, hasTapAction: true));
    handle.dispose();
  });

  testWidgets('Auswahl: Projekte stehen unter ihrer Gruppe', (tester) async {
    final d = _data();
    await tester.binding.setSurfaceSize(const Size(600, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => pickProject(context, d, title: 'Wahl'),
          child: const Text('öffnen'),
        ),
      ),
    ));
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    final y = [
      for (final t in [
        fallbackProjectName,
        'Projekt 3',
        'Kunde A',
        'Projekt 1',
        'Projekt 2',
        'Projekt 4',
      ])
        tester.getCenter(find.text(t)).dy,
    ];
    expect([...y]..sort(), y);
    // Leere Gruppen tauchen nicht auf.
    expect(find.text('Leer'), findsNothing);
  });
}
