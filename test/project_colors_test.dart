import 'dart:convert';

import 'package:antatime/app_state.dart';
import 'package:antatime/balance.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/sync/sync_records.dart';
import 'package:antatime/widgets/day_bars.dart';
import 'package:antatime/widgets/project_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

AppData _data({bool colors = true, int projects = 2}) => AppData(
      sessions: [],
      absences: [],
      settings: Settings(
          startDate: DateTime(2026, 1, 1),
          projectBooking: true,
          projectColors: colors),
      projects: [
        for (var i = 1; i <= projects; i++) Project(id: 'p$i', name: 'Projekt $i'),
      ],
    );

/// Kontrast nach WCAG (1 bis 21).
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

  test('Einstellungen: aus als Standard, Ungültiges wird übergangen', () {
    final s = Settings();
    expect(s.projectColors, isFalse);
    expect(s.toJson()['projectColors'], isFalse);
    expect(s.toJson().containsKey('projectColorMap'), isFalse);

    final read = Settings.fromJson({
      'projectColors': true,
      'projectColorMap': {
        'b': 2,
        'a': 0,
        'zu groß': projectColorCount,
        'negativ': -1,
        'text': 'x',
        '': 1,
      },
    });
    expect(read.projectColors, isTrue);
    expect(read.projectColorMap, {'a': 0, 'b': 2});
    // Kanonisch (nach ID sortiert), damit der Sync-Vergleich stabil ist.
    expect(jsonEncode(read.toJson()['projectColorMap']), '{"a":0,"b":2}');
  });

  test('Angezeigt nur eingeschaltet und mit weiteren Projekten', () {
    expect(_data().showProjectColors, isTrue);
    expect(_data(colors: false).showProjectColors, isFalse);
    expect(_data(projects: 0).showProjectColors, isFalse);
    expect((_data()..settings.projectBooking = false).showProjectColors,
        isFalse);
  });

  test('Automatische Farbe: der am wenigsten belegte Platz', () {
    final d = _data(projects: projectColorCount + 2);
    expect(d.nextProjectColor(assignedOnly: true), 0);
    expect(d.assignProjectColors(), isTrue);
    final colors = [for (final p in d.projects) d.projectColorIndex(p.id)];
    // Erst jeder Platz einmal, dann wieder von vorn.
    expect(colors, [0, 1, 2, 3, 4, 5, 0, 1]);
    expect(d.assignProjectColors(), isFalse);

    // Ein frei gewordener Platz wird zuerst wieder vergeben.
    d.projects.removeWhere((p) => p.id == 'p3');
    expect(d.nextProjectColor(), 2);
    // Ohne gespeicherte Farbe zählt die angezeigte Ersatzfarbe mit – sonst
    // bekäme ein neues Projekt dieselbe.
    final one = _data(projects: 1);
    final shown = one.projectColorIndex('p1')!;
    expect(one.settings.projectColorMap, isEmpty);
    expect(one.nextProjectColor(), shown == 0 ? 1 : 0);
    expect(one.nextProjectColor(except: 'p1'), 0);
    // Von Hand gewählte Farben bleiben, das Standardprojekt hat keine.
    d.settings.projectColorMap['p1'] = 4;
    expect(d.projectColorIndex('p1'), 4);
    expect(d.projectColorIndex(null), isNull);
    expect(d.projectColorIndex('gelöscht'), isNull);
  });

  test('Ohne Zuweisung: aus der ID abgeleitet, überall gleich', () {
    final d = _data();
    expect(d.settings.projectColorMap, isEmpty);
    expect(d.projectColorIndex('p1'), fallbackProjectColor('p1'));
    expect(fallbackProjectColor('p-kunde-a'), fallbackProjectColor('p-kunde-a'));
    for (final id in ['', 'a', 'p1', 'mjq3x8k1abc', 'ä' * 80]) {
      expect(fallbackProjectColor(id), inInclusiveRange(0, projectColorCount - 1));
    }
  });

  test('Palette: je Platz eine Farbe mit genug Kontrast, hell und dunkel', () {
    expect(projectColorNames, hasLength(projectColorCount));
    for (final brightness in Brightness.values) {
      final scheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFF00796B), brightness: brightness);
      final colors = [
        for (var i = 0; i < projectColorCount; i++)
          projectPaletteColor(i, brightness),
      ];
      expect(colors.toSet(), hasLength(projectColorCount));
      for (final c in colors) {
        // Grafische Elemente brauchen mindestens 3:1 (WCAG 1.4.11) – auch
        // auf den getönten Flächen von Dialogen und Karten.
        expect(_contrast(c, scheme.surface), greaterThan(3));
        expect(_contrast(c, scheme.surfaceContainerHigh), greaterThan(3));
        expect(c, isNot(scheme.primary));
      }
    }
  });

  test('Sync und Export: Farben als Einstellungen, Projekt unverändert', () {
    final d = _data()..assignProjectColors();
    final records = recordsOf(d);
    expect(records['c:projectColors'], 'true');
    expect(records['c:projectColorMap'], '{"p1":0,"p2":1}');
    // Das Projekt selbst bleibt im bisherigen Format (ältere Versionen).
    expect(jsonDecode(records['p:p1']!), {'id': 'p1', 'name': 'Projekt 1'});
    expect(SyncState.schema, greaterThanOrEqualTo(5));

    final other = _data(colors: false);
    records.forEach((name, content) =>
        applyRecord(other, name, jsonDecode(content)));
    expect(other.settings.projectColors, isTrue);
    expect(other.projectColorIndex('p2'), 1);
    expect(recordsOf(other), records);
    applyRecord(other, 'c:projectColorMap', null, deleted: true);
    expect(other.settings.projectColorMap, isEmpty);

    final back = Repository.importJson(Repository.exportJson(d));
    expect(back.settings.projectColors, isTrue);
    expect(back.settings.projectColorMap, {'p1': 0, 'p2': 1});
  });

  test('App: Einschalten vergibt Farben, neue Projekte bekommen eine',
      () async {
    final repo = Repository();
    final state = AppState(repo, await repo.load());
    addTearDown(state.dispose);
    await state.updateSettings((s) => s.projectBooking = true);

    // Ausgeschaltet wird nichts vergeben.
    await state.upsertProject(Project(id: 'p1', name: 'Eins'));
    await state.upsertProject(Project(id: 'p2', name: 'Zwei'));
    expect(state.data.settings.projectColorMap, isEmpty);

    await state.setProjectColors(true);
    expect(state.data.showProjectColors, isTrue);
    expect(state.data.settings.projectColorMap, {'p1': 0, 'p2': 1});

    // Neu: automatisch der nächste freie Platz – oder die gewählte Farbe.
    await state.upsertProject(Project(id: 'p3', name: 'Drei'));
    expect(state.data.projectColorIndex('p3'), 2);
    await state.upsertProject(Project(id: 'p4', name: 'Vier'), color: 5);
    expect(state.data.projectColorIndex('p4'), 5);

    // Umbenennen behält die Farbe, Bearbeiten ändert sie.
    await state.upsertProject(Project(id: 'p1', name: 'Eins neu'));
    expect(state.data.projectColorIndex('p1'), 0);
    await state.upsertProject(Project(id: 'p1', name: 'Eins neu'), color: 3);
    expect(state.data.projectColorIndex('p1'), 3);
    expect((await repo.load()).settings.projectColorMap['p1'], 3);

    // Ausschalten blendet nur aus; die Farben sind danach wieder da.
    await state.setProjectColors(false);
    expect(state.data.showProjectColors, isFalse);
    await state.setProjectColors(true);
    expect(state.data.projectColorIndex('p1'), 3);
    expect(state.data.projectColorIndex('p4'), 5);
  });

  testWidgets('Projektname: Farbpunkt nur mit Projektfarben', (tester) async {
    Future<void> show(AppData d) => tester.pumpWidget(MaterialApp(
        home: Scaffold(body: ProjectLabel(data: d, id: 'p1'))));

    await show(_data(colors: false));
    expect(find.text('Projekt 1'), findsOneWidget);
    expect(find.byType(ProjectDot), findsNothing);

    await show(_data()..assignProjectColors());
    expect(find.text('Projekt 1'), findsOneWidget);
    final dot = tester.widget<ProjectDot>(find.byType(ProjectDot));
    expect(dot.color, projectPaletteColor(0, Brightness.light));
  });

  testWidgets('Zeitstrahl: Legende nennt die Projekte des Tages',
      (tester) async {
    await tester.runAsync(() => initializeDateFormatting('de_DE'));
    final day = DateTime(2026, 11, 2);
    DateTime at(int h) => DateTime(2026, 11, 2, h);
    final d = _data()..assignProjectColors();
    d.sessions.addAll([
      WorkSession(id: 'a', start: at(8), end: at(10), projectId: 'p2'),
      WorkSession(id: 'b', start: at(10), end: at(12)),
      WorkSession(id: 'c', start: at(13), end: at(15), projectId: 'p2'),
    ]);
    final now = at(18);
    final stats = BalanceCalculator(d, now).statsFor(day);

    Future<void> show(AppData? projects) => tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: DayTimeBar(stats: stats, now: now, projects: projects))));

    await show(null);
    expect(find.text('Arbeit'), findsOneWidget);
    expect(find.text('Projekt 2'), findsNothing);

    await show(d);
    expect(find.text('Arbeit'), findsNothing);
    // Jedes Projekt einmal, in der Reihenfolge des Tages.
    expect(find.text('Projekt 2'), findsOneWidget);
    expect(find.text(fallbackProjectName), findsOneWidget);
    expect(find.text('Pause'), findsOneWidget);
    expect(
        find.byTooltip('Projekt 2 08:00 – 10:00 (2:00)'), findsOneWidget);
  });
}
