import 'dart:convert';

import 'package:antatime/app_state.dart';
import 'package:antatime/auto_break.dart';
import 'package:antatime/break_insert.dart';
import 'package:antatime/csv_export.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/sync/sync_records.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

AppData _data({bool booking = true}) => AppData(
      sessions: [],
      absences: [],
      settings: Settings(
          startDate: DateTime(2026, 1, 1), projectBooking: booking),
      projects: [Project(id: 'p1', name: 'Kunde A')],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('Arbeitszeit ohne Projekt bleibt im bisherigen Format', () {
    final s = WorkSession(id: 'a', start: DateTime(2026, 11, 2, 8));
    expect(s.toJson().containsKey('projectId'), isFalse);
    final p = WorkSession.fromJson(
        {...s.toJson(), 'projectId': 'p1'});
    expect(p.projectId, 'p1');
    expect(p.copy().projectId, 'p1');
    expect(WorkSession.fromJson(p.toJson()).projectId, 'p1');
  });

  test('Standardprojekt: Name, unbekannte und gelöschte Projekte', () {
    final d = _data();
    expect(d.projectName(null), fallbackProjectName);
    expect(d.projectName('p1'), 'Kunde A');
    expect(d.projectName('gelöscht'), fallbackProjectName);
    d.settings.defaultProjectName = 'Intern';
    expect(d.projectName(null), 'Intern');
    expect(d.projectName('gelöscht'), 'Intern');
  });

  test('Namen müssen eindeutig sein', () {
    final d = _data();
    expect(d.validateProjectName(' ', id: 'neu'), isNotNull);
    expect(d.validateProjectName('kunde a', id: 'neu'), isNotNull);
    expect(d.validateProjectName('Kunde A', id: 'p1'), isNull);
    expect(d.validateProjectName('allgemein', id: 'neu'), isNotNull);
    expect(d.validateProjectName('Allgemein', id: null), isNull);
    expect(d.validateProjectName('Kunde A', id: null), isNotNull);
    expect(d.validateProjectName('x' * (maxProjectNameLength + 1), id: 'neu'),
        isNotNull);
  });

  test('Start bucht auf das gewählte Projekt, sonst aufs Standardprojekt', () {
    final d = _data();
    final t = DateTime(2026, 11, 2, 8);
    Repository.toggle(d, t, projectId: 'p1', chooseProject: true);
    expect(d.running!.projectId, 'p1');
    Repository.toggle(d, t.add(const Duration(hours: 1)));
    // Ohne Auswahl (Benachrichtigung, Infobereich) nach einer Pause: weiter
    // im letzten Projekt.
    Repository.toggle(d, t.add(const Duration(hours: 2)));
    expect(d.running!.projectId, 'p1');
    expect(d.sessions, hasLength(2));
    Repository.toggle(d, t.add(const Duration(hours: 3)));

    // Nach Feierabend, am nächsten Tag, ausgeschaltet oder ohne Projekte:
    // Standardprojekt.
    String? next(DateTime at, {bool stopped = false}) {
      Repository.toggle(d, at, stoppedToday: stopped);
      final project = d.running!.projectId;
      d.sessions.removeLast();
      return project;
    }

    final later = t.add(const Duration(hours: 4));
    expect(next(later), 'p1');
    expect(next(later, stopped: true), isNull);
    expect(next(t.add(const Duration(days: 1))), isNull);
    d.settings.resumeLastProject = false;
    expect(next(later), isNull);
    expect(d.autoProjectId(later, stoppedToday: false), isNull);
    d.settings
      ..resumeLastProject = true
      ..projectBooking = false;
    expect(next(later), isNull);
    // Ausdrücklich gewählt gilt immer.
    d.settings.projectBooking = true;
    Repository.toggle(d, later, chooseProject: true);
    expect(d.running!.projectId, isNull);
  });

  test('Fortsetzen nach unter einer Minute nur im selben Projekt', () {
    final t = DateTime(2026, 11, 2, 8);
    final again = t.add(const Duration(hours: 1, seconds: 20));
    AppData paused() {
      final d = _data();
      Repository.toggle(d, t, projectId: 'p1', chooseProject: true);
      Repository.toggle(d, t.add(const Duration(hours: 1)));
      return d;
    }

    // Ohne Auswahl: fortsetzen, das Projekt bleibt.
    var d = paused();
    Repository.toggle(d, again);
    expect(d.sessions, hasLength(1));
    expect(d.running!.projectId, 'p1');

    // Dasselbe Projekt gewählt: fortsetzen.
    d = paused();
    Repository.toggle(d, again, projectId: 'p1', chooseProject: true);
    expect(d.sessions, hasLength(1));

    // Anderes Projekt gewählt: neuer Abschnitt.
    d = paused();
    Repository.toggle(d, again, chooseProject: true);
    expect(d.sessions, hasLength(2));
    expect(d.running!.projectId, isNull);
  });

  test('Sync: Projekte und Einstellungen als eigene Datensätze', () {
    final d = _data()..settings.defaultProjectName = 'Intern';
    d.sessions.add(WorkSession(
        id: 's1',
        start: DateTime(2026, 11, 2, 8),
        end: DateTime(2026, 11, 2, 9),
        projectId: 'p1'));
    final records = recordsOf(d);
    expect(jsonDecode(records['p:p1']!), {'id': 'p1', 'name': 'Kunde A'});
    expect(records['c:projectBooking'], 'true');
    expect(records['c:defaultProjectName'], '"Intern"');
    expect(records['c:resumeLastProject'], 'true');
    expect(contentOf(d, 'p:p1'), records['p:p1']);
    expect(contentOf(d, 'p:fehlt'), isNull);

    final other = _data(booking: false)..projects.clear();
    records.forEach((name, content) =>
        applyRecord(other, name, jsonDecode(content)));
    expect(other.projects.single.name, 'Kunde A');
    expect(other.settings.projectBooking, isTrue);
    expect(other.projectName(null), 'Intern');
    expect(other.sessions.single.projectId, 'p1');
    expect(recordsOf(other), records);

    // Umbenennen und Löschen.
    applyRecord(other, 'p:p1', {'id': 'p1', 'name': 'Kunde B'});
    expect(other.projects.single.name, 'Kunde B');
    applyRecord(other, 'p:p1', null, deleted: true);
    expect(other.projects, isEmpty);
    expect(other.projectName('p1'), 'Intern');

    // Ungültiges ändert nichts.
    other.projects.add(Project(id: 'p2', name: 'Bleibt'));
    expect(() => applyRecord(other, 'p:p2', {'id': 'p3', 'name': 'x'}),
        throwsFormatException);
    expect(() => applyRecord(other, 'p:p2', {'id': 'p2'}),
        throwsFormatException);
    expect(other.projects.single.name, 'Bleibt');
  });

  test('Export und Import enthalten die Projekte', () {
    final d = _data();
    d.sessions.add(WorkSession(
        id: 's1',
        start: DateTime(2026, 11, 2, 8),
        end: DateTime(2026, 11, 2, 9),
        projectId: 'p1'));
    final back = Repository.importJson(Repository.exportJson(d));
    expect(back.projects.single.name, 'Kunde A');
    expect(back.sessions.single.projectId, 'p1');
    expect(back.settings.projectBooking, isTrue);
    // Exporte ohne Projekte (ältere Versionen) bleiben lesbar.
    final old = jsonDecode(Repository.exportJson(d)) as Map<String, dynamic>
      ..remove('projects');
    expect(Repository.importJson(jsonEncode(old)).projects, isEmpty);
  });

  test('Nachträgliche und automatische Pause behalten das Projekt', () {
    final day = DateTime(2026, 11, 2);
    final parts = insertBreak([
      WorkSession(
          id: 's1',
          start: day.add(const Duration(hours: 8)),
          end: day.add(const Duration(hours: 16)),
          projectId: 'p1'),
    ], day.add(const Duration(hours: 12)), day.add(const Duration(hours: 13)))!;
    expect(parts.map((s) => s.projectId), ['p1', 'p1']);

    final d = _data()
      ..settings.autoBreak = true
      ..sessions.add(WorkSession(
          id: 's1',
          start: day.add(const Duration(hours: 8)),
          projectId: 'p1'));
    var r = applyAutoBreak(
        d, day.add(const Duration(hours: 12, minutes: 5)), AutoBreakStep.none);
    expect(r.step, AutoBreakStep.paused);
    r = applyAutoBreak(
        d, day.add(const Duration(hours: 12, minutes: 31)), r.step);
    expect(d.running!.projectId, 'p1');
  });

  test('CSV: Spalte je Projekt nur mit eingeschalteten Projekten', () async {
    await initializeDateFormatting('de_DE');
    final d = _data()..settings.defaultProjectName = 'Intern';
    final day = DateTime(2026, 11, 2);
    d.sessions.addAll([
      WorkSession(
          id: 's1',
          start: day.add(const Duration(hours: 8)),
          end: day.add(const Duration(hours: 10))),
      WorkSession(
          id: 's2',
          start: day.add(const Duration(hours: 10)),
          end: day.add(const Duration(hours: 11, minutes: 30)),
          projectId: 'p1'),
      WorkSession(
          id: 's3',
          start: day.add(const Duration(hours: 12)),
          end: day.add(const Duration(hours: 13)),
          projectId: 'gelöscht'),
    ]);
    final now = DateTime(2026, 11, 3, 12);
    var lines = exportCsv(d, day, day, now: now).split('\r\n');
    expect(lines[0], endsWith(';Notizen;Projekte (h)'));
    expect(lines[1], endsWith(';Intern 3,00 | Kunde A 1,50'));
    expect(lines[2], endsWith(';'));

    d.settings.projectBooking = false;
    lines = exportCsv(d, day, day, now: now).split('\r\n');
    expect(lines[0], endsWith(';Notizen'));
  });

  test('App: Nach einer Pause ist das letzte Projekt vorausgewählt',
      () async {
    final repo = Repository();
    final state = AppState(repo, await repo.load());
    addTearDown(state.dispose);
    final t = DateTime.now().subtract(const Duration(minutes: 30));
    await state.importData(AppData(
      sessions: [
        // Gestern zählt nicht.
        WorkSession(
            id: 'alt',
            start: t.subtract(const Duration(days: 1, minutes: 10)),
            end: t.subtract(const Duration(days: 1)),
            projectId: 'p2'),
        WorkSession(
            id: 's1',
            start: t,
            end: t.add(const Duration(minutes: 10)),
            projectId: 'p1'),
      ],
      absences: [],
      settings: Settings(projectBooking: true),
      projects: [
        Project(id: 'p1', name: 'Kunde A'),
        Project(id: 'p2', name: 'Angebot'),
      ],
    ));
    expect(state.data.resumeProjectId(t.subtract(const Duration(days: 1))),
        'p2');
    expect(state.resumeProject, 'p1');

    // Start ohne Auswahl (Infobereich): weiter im letzten Projekt.
    await state.toggle(to: true);
    expect(state.data.running!.projectId, 'p1');
    expect(state.data.sessions, hasLength(3));
    // Ausdrücklich das Standardprojekt gewählt: gilt.
    await state.toggle(to: false);
    await state.importData(AppData(
      sessions: [
        for (final s in state.data.sessions)
          s..end = s.end?.subtract(const Duration(minutes: 5)),
      ],
      absences: [],
      settings: state.data.settings,
      projects: state.data.projects,
    ));
    await state.toggle(to: true, chooseProject: true);
    expect(state.data.running!.projectId, isNull);

    // Nach Feierabend beginnt der nächste Start im Standardprojekt.
    await state.switchProject('p2');
    await state.finishDay();
    expect(state.data.resumeProjectId(DateTime.now()), 'p2');
    expect(state.resumeProject, isNull);

    // Ohne Projekte bleibt es beim Standardprojekt.
    // (Ende zurückverlegt: Unter einer Minute würde nur fortgesetzt.)
    await state.updateSettings((s) => s.projectBooking = false);
    await state.importData(AppData(
      sessions: [
        for (final s in state.data.sessions)
          s..end = s.end?.subtract(const Duration(minutes: 2)),
      ],
      absences: [],
      settings: state.data.settings,
      projects: state.data.projects,
    ));
    await state.toggle(to: true);
    expect(state.data.running!.projectId, isNull);
  });

  test('Standardprojekt je Wochentag', () {
    final d = _data()..projects.add(Project(id: 'p2', name: 'Angebot'));
    // Montag, 2.11.2026.
    final mon = DateTime(2026, 11, 2, 8);
    final tue = mon.add(const Duration(days: 1));
    d.settings.weekdayProjects = {1: 'p1', 3: 'gelöscht'};
    expect(d.dayProjectId(mon), 'p1');
    expect(d.dayProjectId(tue), isNull);
    expect(d.dayProjectId(tue.add(const Duration(days: 1))), isNull);

    // Erster Start des Tages ohne Auswahl: Projekt des Wochentags.
    Repository.toggle(d, mon);
    expect(d.running!.projectId, 'p1');
    Repository.toggle(d, mon.add(const Duration(hours: 1)));
    // Ausdrücklich das Standardprojekt gewählt, danach Pause: Es bleibt dabei.
    Repository.toggle(d, mon.add(const Duration(hours: 2)), chooseProject: true);
    expect(d.running!.projectId, isNull);
    Repository.toggle(d, mon.add(const Duration(hours: 3)));
    final later = mon.add(const Duration(hours: 4));
    expect(d.autoProjectId(later, stoppedToday: false), isNull);
    // Nach Feierabend oder ohne „im letzten Projekt weiter“: wieder das
    // Projekt des Wochentags.
    expect(d.autoProjectId(later, stoppedToday: true), 'p1');
    d.settings.resumeLastProject = false;
    expect(d.autoProjectId(later, stoppedToday: false), 'p1');
    expect(d.autoProjectId(tue, stoppedToday: false), isNull);
    // Ohne Projekte gilt nichts davon.
    d.settings.projectBooking = false;
    expect(d.dayProjectId(mon), isNull);
    expect(d.autoProjectId(later, stoppedToday: false), isNull);

    // Einstellung: gespeichert, synchronisiert und beim Lesen bereinigt.
    final json = d.settings.toJson();
    expect(json['weekdayProjects'], {'1': 'p1', '3': 'gelöscht'});
    expect(recordsOf(d)['c:weekdayProjects'], '{"1":"p1","3":"gelöscht"}');
    expect(
        Settings.fromJson({
          'weekdayProjects': {'1': 'p1', '8': 'x', 'a': 'y', '2': 5, '4': ''}
        }).weekdayProjects,
        {1: 'p1'});
    expect(Settings().toJson().containsKey('weekdayProjects'), isFalse);
    final other = _data();
    applyRecord(other, 'c:weekdayProjects', {'5': 'p1'});
    expect(other.settings.weekdayProjects, {5: 'p1'});
    applyRecord(other, 'c:weekdayProjects', null);
    expect(other.settings.weekdayProjects, isEmpty);
  });

  test('Sync: Neue Einstellungen überschreiben nach dem Update nichts', () {
    // Gerät mit dieser Version, Projekte eingeschaltet.
    final a = _data(booking: false)..settings.defaultProjectName = 'Intern';
    final stA = SyncState(url: 'x', code: 'y')
      ..diffLocal(recordsOf(a), DateTime.fromMillisecondsSinceEpoch(1000));
    // Neu eingerichteter Sync: Die Einstellungen dieses Geräts sind sein
    // Stand, kein „uralter“ Standardwert – sie gewinnen gegen ein später
    // beitretendes Gerät.
    expect(stA.records['c:defaultProjectName']!.modified, greaterThan(0));
    expect(stA.records['c:projectBooking']!.modified, greaterThan(0));
    a.settings
      ..projectBooking = true
      ..defaultProjectName = 'Intern GmbH';
    stA.diffLocal(recordsOf(a), DateTime.fromMillisecondsSinceEpoch(2000));
    expect(stA.records['c:projectBooking']!.modified, greaterThan(0));

    // Gerät, das die neuen Einstellungen noch nie gesehen hat.
    final b = _data(booking: false)..projects.clear();
    final known = recordsOf(b)
      ..removeWhere((k, _) =>
          k == 'c:projectBooking' ||
          k == 'c:resumeLastProject' ||
          k == 'c:defaultProjectName' ||
          k == 'c:weekdayProjects');
    final stB = SyncState(url: 'x', code: 'y')
      ..diffLocal(known, DateTime.fromMillisecondsSinceEpoch(500));
    for (final e in stB.records.values) {
      e.pending = false;
    }
    // Nach dem Update: Die Standardwerte gelten als „uralt“ …
    stB.diffLocal(recordsOf(b), DateTime.fromMillisecondsSinceEpoch(9000));
    expect(stB.records['c:projectBooking']!.modified, 0);
    expect(stB.records['c:projectBooking']!.pending, isTrue);
    // … und der Stand des anderen Geräts gewinnt.
    for (final name in ['c:projectBooking', 'c:defaultProjectName']) {
      final e = stA.records[name]!;
      stB.applyRemote(b, name, e.modified, jsonDecode(e.content!),
          deleted: false);
    }
    expect(b.settings.projectBooking, isTrue);
    expect(b.projectName(null), 'Intern GmbH');
    // Eine später geänderte Einstellung bekommt wieder einen Zeitstempel.
    b.settings.projectBooking = false;
    stB.diffLocal(recordsOf(b), DateTime.fromMillisecondsSinceEpoch(9500));
    expect(stB.records['c:projectBooking']!.modified, greaterThan(9000));
  });

  test('Sync: Nach dem Update kommen Projekte und Buchungen noch an', () {
    final session = WorkSession(
        id: 's1',
        start: DateTime(2026, 11, 2, 8),
        end: DateTime(2026, 11, 2, 9),
        projectId: 'p1');
    final withProject = jsonEncode(session.toJson());
    final without = jsonEncode((session.copy()..projectId = null).toJson());
    // Zustand, wie ihn die ältere Version hinterlassen hat: Projekt
    // unverstanden (ohne Inhalt), Arbeitszeit ohne `projectId`, dazu eine
    // gelöschte Arbeitszeit und eine eigene, noch nicht hochgeladene Änderung.
    final old = {
      'url': 'x',
      'code': 'y',
      'seq': 42,
      'clock': 5000,
      'records': {
        'p:p1': [null, 3000],
        's:s1': [without, 4000],
        's:weg': [null, 3500],
        's:neu': ['{}', 4500, 1],
        's:auch-weg': [null, 4600, 1],
      },
    };
    final st = SyncState.fromJson(old);
    expect(st.seq, 0);
    expect(st.records.keys, ['s:s1', 's:neu', 's:auch-weg']);
    expect(st.records['s:s1']!.modified, 3999);
    expect(st.records['s:neu']!.modified, 4500);

    final b = _data(booking: false)
      ..projects.clear()
      ..sessions.add(session.copy()..projectId = null);
    expect(
        st.applyRemote(b, 'p:p1', 3000, {'id': 'p1', 'name': 'Kunde A'},
            deleted: false),
        isTrue);
    expect(st.applyRemote(b, 's:s1', 4000, jsonDecode(withProject),
        deleted: false), isTrue);
    expect(b.projects.single.name, 'Kunde A');
    expect(b.sessions.single.projectId, 'p1');
    expect(st.records['s:s1']!.pending, isFalse);

    // Gespeichert und wieder gelesen: kein zweites Mal von vorn.
    st.seq = 7;
    final again = SyncState.fromJson(
        jsonDecode(jsonEncode(st.toJson())) as Map<String, dynamic>);
    expect(again.seq, 7);
    expect(again.records['s:s1']!.modified, 4000);
  });

  test('Pause löschen: verschiedene Projekte bleiben getrennt', () {
    final t = DateTime(2026, 11, 2, 8);
    AppData day(String? first, String? second) => _data()
      ..sessions.addAll([
        WorkSession(
            id: 'a',
            start: t,
            end: t.add(const Duration(hours: 1)),
            projectId: first),
        WorkSession(
            id: 'b',
            start: t.add(const Duration(hours: 2)),
            end: t.add(const Duration(hours: 3)),
            projectId: second),
      ]);

    var d = day('p1', null);
    expect(Repository.mergeSessions(d, 'a', 'b'), isTrue);
    expect(d.sessions, hasLength(2));
    expect(d.sessions.first.end, d.sessions.last.start);
    expect(d.sessions.map((s) => s.projectId), ['p1', null]);

    // Dasselbe Projekt – auch zwei gelöschte – wird wie bisher zusammengefasst.
    d = day('p1', 'p1');
    expect(Repository.mergeSessions(d, 'a', 'b'), isTrue);
    expect(d.sessions.single.end, t.add(const Duration(hours: 3)));
    expect(d.sessions.single.projectId, 'p1');
    d = day('weg', null);
    Repository.mergeSessions(d, 'a', 'b');
    expect(d.sessions, hasLength(1));
  });

  test('Projektnamen in die Notizen schreiben', () {
    final d = _data()..projects.add(Project(id: 'p2', name: 'Angebot'));
    final t = DateTime(2026, 11, 2, 8);
    WorkSession at(int h, String? project, [String? note]) => WorkSession(
        id: 's$h',
        start: t.add(Duration(hours: h)),
        end: t.add(Duration(hours: h + 1)),
        projectId: project,
        note: note);
    d.sessions.addAll([
      at(0, 'p1'),
      at(1, 'p1', 'Telefonat'),
      at(2, 'p2'),
      at(3, null, 'ohne Projekt'),
      at(4, 'gelöscht'),
      at(5, 'p1', 'x' * maxNoteLength),
    ]);
    expect(d.bookedOnProjects(), 4);
    expect(d.bookedOnProjects(only: 'p1'), 3);

    expect(d.writeProjectNotes(only: 'p1'), (changed: 2, skipped: 1));
    expect(d.sessions.map((s) => s.note), [
      'Projekt: Kunde A',
      'Projekt: Kunde A\nTelefonat',
      null,
      'ohne Projekt',
      null,
      // Zu lang für die Zeile: bleibt, wie sie ist.
      'x' * maxNoteLength,
    ]);
    // Die Buchung selbst bleibt.
    expect(d.sessions.first.projectId, 'p1');

    // Alle – ohne die schon beschrifteten ein zweites Mal.
    expect(d.writeProjectNotes(), (changed: 1, skipped: 1));
    expect(d.sessions[2].note, 'Projekt: Angebot');
    expect(d.writeProjectNotes(), (changed: 0, skipped: 1));
  });

  test('App: Löschen und Ausschalten schreiben auf Wunsch die Notiz',
      () async {
    final repo = Repository();
    final state = AppState(repo, await repo.load());
    addTearDown(state.dispose);
    final t = DateTime.now().subtract(const Duration(hours: 5));
    await state.importData(AppData(
      sessions: [
        for (final (i, p) in ['p1', 'p2', 'p3'].indexed)
          WorkSession(
              id: 's$i',
              start: t.add(Duration(hours: i)),
              end: t.add(Duration(hours: i, minutes: 30)),
              projectId: p),
      ],
      absences: [],
      settings: Settings(projectBooking: true),
      projects: [
        for (final p in ['p1', 'p2', 'p3']) Project(id: p, name: 'Name $p'),
      ],
    ));

    await state.updateSettings((s) => s.weekdayProjects = {1: 'p1', 2: 'p3'});
    await state.deleteProject('p1');
    // Gelöscht ist es auch kein Standardprojekt eines Wochentags mehr.
    expect((await repo.load()).settings.weekdayProjects, {2: 'p3'});
    await state.deleteProject('p2', writeNotes: true);
    var loaded = await repo.load();
    expect(loaded.sessions.map((s) => s.note),
        [null, 'Projekt: Name p2', null]);
    expect(loaded.projects.single.id, 'p3');

    await state.disableProjectBooking();
    expect((await repo.load()).sessions.last.note, isNull);
    await state.updateSettings((s) => s.projectBooking = true);
    await state.disableProjectBooking(writeNotes: true);
    loaded = await repo.load();
    expect(loaded.settings.projectBooking, isFalse);
    expect(loaded.sessions.last.note, 'Projekt: Name p3');
    expect(loaded.sessions.last.projectId, 'p3');
  });

  test('App: Projekte verwalten, wechseln und Einstellung umschalten',
      () async {
    final repo = Repository();
    final state = AppState(repo, await repo.load());
    addTearDown(state.dispose);

    await state.updateSettings((s) => s.projectBooking = true);
    expect(await state.upsertProject(Project(id: 'p1', name: ' Kunde A ')),
        isNull);
    expect(await state.upsertProject(Project(id: 'p2', name: 'kunde a')),
        isNotNull);
    expect(await state.upsertProject(Project(id: 'p2', name: 'Angebot')),
        isNull);
    expect(state.data.projects.map((p) => p.name), ['Angebot', 'Kunde A']);
    expect(await state.renameDefaultProject('Angebot'), isNotNull);
    // Geprüft wird auf frisch geladenen Daten, nicht auf dem Stand im
    // Speicher (z. B. ein Projekt aus einem anderen Tab).
    final elsewhere = await repo.load();
    elsewhere.projects.add(Project(id: 'p9', name: 'Neu'));
    await repo.saveProjects(elsewhere.projects);
    expect(state.data.projects.any((p) => p.id == 'p9'), isFalse);
    expect(await state.renameDefaultProject('neu'), isNotNull);
    await state.deleteProject('p9');
    expect(await state.renameDefaultProject('Intern'), isNull);
    expect((await repo.load()).projectName(null), 'Intern');

    await state.toggle(to: true, projectId: 'p1', chooseProject: true);
    expect(state.data.running!.projectId, 'p1');
    // Läuft erst seit eben: umbuchen statt teilen.
    await state.switchProject('p2');
    expect(state.data.sessions, hasLength(1));
    expect(state.data.running!.projectId, 'p2');
    // Dasselbe Projekt: nichts zu tun.
    await state.switchProject('p2');
    expect(state.data.sessions, hasLength(1));

    // Läuft schon länger: endet, und ohne Pause beginnt die nächste.
    final started = DateTime.now().subtract(const Duration(hours: 1));
    await state.importData(AppData(
      sessions: [WorkSession(id: 's1', start: started, projectId: 'p2')],
      absences: [],
      settings: state.data.settings,
      projects: state.data.projects,
    ));
    await state.switchProject(null);
    expect(state.data.sessions, hasLength(2));
    expect(state.data.sessions.first.end, state.data.running!.start);
    expect(state.data.sessions.first.projectId, 'p2');
    expect(state.data.running!.projectId, isNull);
    expect(state.calc.statsFor(state.now).breaks, Duration.zero);

    // Ausgeschaltet bleibt alles erhalten; ein Start bucht aufs
    // Standardprojekt. Wieder eingeschaltet ist alles wie zuvor.
    await state.toggle(to: false);
    await state.updateSettings((s) => s.projectBooking = false);
    await state.deleteProject('p1');
    expect(state.data.projects.single.id, 'p2');
    expect(state.data.sessions.first.projectId, 'p2');
    await state.updateSettings((s) => s.projectBooking = true);
    final loaded = await repo.load();
    expect(loaded.projects.single.name, 'Angebot');
    expect(loaded.projectName(loaded.sessions.first.projectId), 'Angebot');
    expect(loaded.projectName('p1'), 'Intern');
  });
}
