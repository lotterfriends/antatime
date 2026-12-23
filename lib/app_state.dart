import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/widgets.dart';

import 'absence_calendar.dart';
import 'absence_sort.dart';
import 'auto_break.dart';
import 'auto_track.dart';
import 'backup/auto_backup.dart';
import 'balance.dart';
import 'break_insert.dart';
import 'forgotten_stop.dart';
import 'format.dart';
import 'home_widget.dart';
import 'bulk_entry.dart';
import 'desktop/autostart.dart';
import 'models.dart';
import 'notification_service.dart';
import 'presence.dart';
import 'presence_events.dart';
import 'project_budget.dart';
import 'reminder.dart';
import 'repository.dart';
import 'sync/sync_service.dart';
import 'sync/tab_coordination.dart';
import 'tray_icon_style.dart';
import 'update/update_service.dart';

class AppState extends ChangeNotifier with WidgetsBindingObserver {
  AppState(this._repo, this.data, {SyncService? sync, AutoBackup? backups})
      : backups = backups ?? AutoBackup.platform(),
        sync = sync ??
            SyncService(_repo, nativeChanges: _repo.takeNativeChanges) {
    WidgetsBinding.instance.addObserver(this);
    // Vom Hintergrund-Sync ohne Fenster gestartet (Android): kein Takt, bis
    // die App sichtbar wird (siehe didChangeAppLifecycleState).
    if (!_pauseTickerInBackground ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _startTicker();
    }
    NotificationService.instance.onToggle = toggle;
    NotificationService.instance.onStart = () => toggle(to: true);
    NotificationService.instance.onPause = () => toggle(to: false);
    NotificationService.instance.onFinish = finishDay;
    NotificationService.instance.onDataChanged = reload;
    NotificationService.instance.onSyncNow =
        () => this.sync.syncNow(const Duration(seconds: 30));
    // Start/Pause im Widget auf dem Startbildschirm (iOS).
    HomeWidget.instance.listen(toggle);
    PresenceService.instance.listen(presenceEvent);
    this.sync.onRemoteData = _onRemoteData;
    // Sync ein-/ausgeschaltet: Hintergrund-Sync entsprechend anpassen.
    this.sync.addListener(_updateBackgroundSync);
    // Im Browser: Änderungen anderer Tabs sofort übernehmen (und, falls
    // dieser Tab die Sync-Verbindung hält, gleich weitergeben).
    _tabChanges = otherTabChanges().listen((_) {
      _tabReload?.cancel();
      _tabReload = Timer(const Duration(milliseconds: 200), reload);
    });
  }

  StreamSubscription<void>? _tabChanges;
  Timer? _tabReload;

  final Repository _repo;
  AppData data;

  /// Optionale Synchronisation mit anderen Geräten.
  final SyncService sync;

  /// Automatische Sicherungen auf diesem Gerät (`null` im Browser).
  final AutoBackup? backups;
  Timer? _ticker;

  void _startTicker() {
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  /// Android: Die App läuft mit Hintergrund-Sync auch ohne sichtbares
  /// Fenster weiter – dann nicht jede Sekunde aufwachen. Desktop braucht den
  /// Takt weiterhin (Infobereich), auch bei verstecktem Fenster.
  static bool get _pauseTickerInBackground =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  DateTime now = DateTime.now();
  int _tickCount = 0;

  /// Rechner für [data] und [now] – wiederverwendet, solange sich beides
  /// nicht ändert (er sammelt intern Zwischenergebnisse wie Feiertage).
  BalanceCalculator get calc {
    final c = _calc;
    if (c != null && identical(c.data, data) && c.now == now) return c;
    return _calc = BalanceCalculator(data, now);
  }

  BalanceCalculator? _calc;

  /// Stundenkonto (siehe [BalanceCalculator.balance]). Der Teil bis gestern
  /// ändert sich nur mit den Daten und wird zwischengespeichert – sonst
  /// würde jede Sekunde jeder Tag seit Erfassungsbeginn neu berechnet.
  Duration get balance {
    final today = dayOf(now);
    if (!identical(_pastFor, data) || _pastDay != today) {
      _past = calc.balanceBefore(today);
      _pastFor = data;
      _pastDay = today;
    }
    return _past + calc.balanceToday();
  }

  /// Gearbeitete Zeit je Projekt (siehe [projectUsage]); der Teil bis
  /// gestern ist wie bei [balance] zwischengespeichert.
  Map<String?, Duration> get usageByProject {
    final today = dayOf(now);
    if (!identical(_pastUsageFor, data) || _pastUsageDay != today) {
      _pastUsage = projectUsage(calc, before: today);
      _pastUsageFor = data;
      _pastUsageDay = today;
    }
    final out = {..._pastUsage};
    projectUsage(calc, from: today).forEach(
        (id, t) => out.update(id, (v) => v + t, ifAbsent: () => t));
    return out;
  }

  Map<String?, Duration> _pastUsage = const {};
  AppData? _pastUsageFor;
  DateTime? _pastUsageDay;

  Duration _past = Duration.zero;
  AppData? _pastFor;
  DateTime? _pastDay;

  bool get isRunning => data.running != null;

  /// Heute wurde „Feierabend“ gewählt (Benachrichtigung/Infobereich).
  bool stoppedToday = false;

  /// Zählt Start/Pause/Feierabend durch den Nutzer – damit
  /// [waitForStaleRunningSync] nichts nachholt, was er inzwischen selbst
  /// entschieden hat.
  int _userActions = 0;

  void _tick() {
    final before = now;
    now = DateTime.now();
    // Regelmäßig neu laden, damit Aktionen aus der Benachrichtigung
    // (Hintergrund-Isolate) auch bei geöffneter App ankommen.
    if (before.minute != now.minute) {
      unawaited(checkAutoBreak());
      unawaited(backupIfDue());
      // Beginn/Ende des Zeitraums, in dem die Steuer-Benachrichtigung auch
      // ohne laufende Arbeitszeit angezeigt wird.
      final visible = trackingNotificationVisible(data, now);
      if (visible != _notificationVisible) {
        _notificationVisible = visible;
        unawaited(_syncNotification());
      }
    }
    if (++_tickCount % 5 == 0) {
      _reloadIfChanged();
    } else if (isRunning || before.minute != now.minute) {
      // Ohne laufende Zeit ändert sich die Anzeige höchstens minütlich.
      notifyListeners();
    }
  }

  bool? _notificationVisible;

  /// Daten, wie sie zuletzt geladen wurden (zum Vergleich in
  /// [_reloadIfChanged]).
  String? _loadedJson;

  static String _json(AppData d) =>
      Repository.exportJson(d, now: DateTime(2000));

  /// Wie [reload], meldet aber nur echte Änderungen weiter – das
  /// regelmäßige Nachsehen soll nicht jedes Mal alles neu aufbauen und den
  /// Sync vergleichen lassen.
  Future<void> _reloadIfChanged() async {
    final before = data;
    final fresh = await _repo.exclusive(_repo.load);
    final stopped = await _repo.stoppedOn(DateTime.now());
    // Inzwischen wurde hier etwas geändert (oder neu geladen): [fresh] kann
    // von davor stammen und würde die Änderung in der Anzeige bis zum
    // nächsten Nachsehen wieder zurücknehmen.
    if (!identical(before, data)) {
      _loadedJson = null;
      return;
    }
    final json = _json(fresh);
    if (json == (_loadedJson ??= _json(data)) && stopped == stoppedToday) {
      if (isRunning) notifyListeners();
      return;
    }
    data = fresh;
    _loadedJson = json;
    now = DateTime.now();
    stoppedToday = stopped;
    _changed();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startTicker();
      // Danach die Erinnerungen neu planen (neuer Tag, Zeitraum verlängern).
      reload().then((_) {
        // Erst jetzt: Vorher fehlt, was inzwischen über die Benachrichtigung
        // erfasst wurde.
        unawaited(backupIfDue());
        return _syncNotification();
      });
      sync.resume();
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      sync.pause();
      if (_pauseTickerInBackground) {
        _ticker?.cancel();
        _ticker = null;
      }
    }
  }

  /// Änderungen anderer Geräte sind bereits gespeichert.
  void _onRemoteData(AppData remote) {
    // Vorher sichern: Andere Geräte können etwas gelöscht haben.
    unawaited(backupIfDue());
    data = remote;
    now = DateTime.now();
    notifyListeners();
    unawaited(_updateAbsenceCalendar());
    _syncNotification();
  }

  /// Nach jeder lokalen Änderung: Oberfläche aktualisieren und an andere
  /// Geräte weitergeben.
  ///
  /// Alle Änderungen laden die Daten vorher frisch: Andere Tabs, die
  /// Benachrichtigung oder der Sync können sie inzwischen geändert haben.
  /// Sonst würde ein veralteter Stand im Speicher deren Änderungen
  /// überschreiben (und die Löschung an alle Geräte verteilen).
  void _changed() {
    notifyListeners();
    sync.localChanged();
    NotificationService.instance.updateProjectsWidget(data);
    unawaited(_updateAbsenceCalendar());
  }

  Future<void> reload() async {
    data = await _repo.exclusive(_repo.load);
    _loadedJson = null;
    now = DateTime.now();
    stoppedToday = await _repo.stoppedOn(now);
    _changed();
    await checkAutoBreak();
  }

  Future<void> _syncNotification() =>
      NotificationService.instance.update(data);

  /// Start/Pause umschalten. Mit [to] nur, falls nötig: `true` = starten,
  /// `false` = pausieren – entschieden auf frisch geladenen Daten. Sonst
  /// könnte „Starten“ aus einer Erinnerung oder dem Infobereich pausieren,
  /// wenn inzwischen anderswo gestartet wurde.
  ///
  /// Mit [chooseProject] wird beim Start auf [projectId] gebucht (`null` =
  /// Standardprojekt), siehe [Repository.toggle]. Ohne (Infobereich,
  /// Benachrichtigung) geht es nach einer Pause im letzten Projekt weiter,
  /// falls so eingestellt (siehe [resumeProject]).
  Future<void> toggle({
    bool? to,
    String? projectId,
    bool chooseProject = false,
  }) async {
    _userActions++;
    final started = await _repo.exclusive(() async {
      // Vor dem Umschalten frisch laden, falls die Benachrichtigung
      // inzwischen den Zustand geändert hat.
      data = await _repo.load();
      // Verpasste automatische Pause zuerst nachholen, damit z. B. „Pause“
      // die nach der Pause fortgesetzte Arbeitszeit beendet.
      now = DateTime.now();
      if (await _autoBreakLocked()) await _repo.saveSessions(data.sessions);
      if (to != null && (data.running != null) == to) return null;
      final started = Repository.toggle(data, DateTime.now(),
          // Ein inzwischen gelöschtes oder archiviertes Projekt:
          // Standardprojekt.
          projectId: data.activeProjectById(projectId)?.id,
          chooseProject: chooseProject,
          stoppedToday: await _repo.stoppedOn(now));
      now = DateTime.now();
      await _repo.saveSessions(data.sessions);
      if (started) {
        await _repo.clearStopped();
        stoppedToday = false;
      }
      return started;
    });
    _changed();
    if (started == true) await NotificationService.instance.requestPermission();
    await _syncNotification();
  }

  /// Projekt, das für den nächsten Start vorausgewählt ist (`null` =
  /// Standardprojekt): nach einer Pause das zuletzt bebuchte von heute, nach
  /// „Feierabend“ und an einem neuen Tag wieder das Standardprojekt (siehe
  /// [AppData.autoProjectId]).
  String? get resumeProject =>
      data.autoProjectId(now, stoppedToday: stoppedToday);

  /// Bucht die laufende Arbeitszeit ab jetzt auf das Projekt [projectId]
  /// (`null` = Standardprojekt): Sie endet, und ohne Pause beginnt eine neue
  /// im anderen Projekt. Läuft sie erst seit weniger als einer Minute, wird
  /// sie stattdessen umgebucht.
  Future<void> switchProject(String? projectId) async {
    final changed = await _repo.exclusive(() async {
      data = await _repo.load();
      now = DateTime.now();
      final running = data.running;
      final target = data.activeProjectById(projectId)?.id;
      if (running == null || data.projectById(running.projectId)?.id == target) {
        return false;
      }
      if (now.difference(running.start) < minBreak) {
        running.projectId = target;
      } else {
        running.end = now;
        data.sessions.add(
            WorkSession(id: newId(), start: now, projectId: target));
      }
      await _repo.saveSessions(data.sessions);
      return true;
    });
    if (!changed) return;
    _userActions++;
    _changed();
    await _syncNotification();
  }

  /// Legt ein Projekt an bzw. benennt es um. Gibt die Fehlermeldung zurück,
  /// falls der Name nicht passt (siehe [AppData.validateProjectName]).
  ///
  /// [color] setzt seine Farbe (Platz in der Palette). Ohne Angabe bekommt
  /// ein neues Projekt bei eingeschalteten Projektfarben automatisch eine
  /// ([AppData.nextProjectColor]); ein bestehendes behält seine.
  Future<String?> upsertProject(Project project, {int? color}) async {
    final error = await _repo.exclusive(() async {
      data = await _repo.load();
      final name = project.name.trim();
      final error = data.validateProjectName(name, id: project.id);
      if (error != null) return error;
      final existing = data.projectById(project.id);
      var settingsChanged = false;
      final colors = data.settings.projectColorMap;
      final newColor = color ??
          (existing == null && data.settings.projectColors
              ? data.nextProjectColor(except: project.id)
              : null);
      if (newColor != null &&
          newColor >= 0 &&
          newColor < projectColorCount &&
          colors[project.id] != newColor) {
        colors[project.id] = newColor;
        settingsChanged = true;
      }
      if (existing != null) {
        existing.name = name;
      } else {
        // Neu: ans Ende. Steht jedes andere Projekt in der Reihenfolge,
        // landet es dort von selbst (nicht aufgeführte kommen ans Ende) –
        // die Reihenfolge bleibt dann unberührt und kann ein gleichzeitiges
        // Umsortieren auf einem anderen Gerät nicht überschreiben. Sonst
        // (noch nach Namen sortiert oder Projekte einer älteren Version)
        // wird die bisherige Reihenfolge samt dem neuen festgeschrieben.
        final order = data.settings.projectOrder.toSet();
        final listed = data.projects.every((p) => order.contains(p.id));
        data.projects.add(Project(id: project.id, name: name));
        if (!listed) {
          data.settings.projectOrder = [for (final p in data.projects) p.id];
          settingsChanged = true;
        }
      }
      if (settingsChanged) await _repo.saveSettings(data.settings);
      data.sortProjectList();
      await _repo.saveProjects(data.projects);
      return null;
    });
    _changed();
    return error;
  }

  /// Schaltet die Projektfarben ein oder aus. Beim Einschalten bekommt jedes
  /// Projekt, das noch keine hat, automatisch eine Farbe
  /// ([AppData.assignProjectColors]); beim Ausschalten bleiben sie
  /// gespeichert.
  Future<void> setProjectColors(bool on) async {
    await _repo.exclusive(() async {
      data = await _repo.load();
      data.settings.projectColors = on;
      if (on) data.assignProjectColors();
      await _repo.saveSettings(data.settings);
    });
    _changed();
  }

  /// Schaltet die Projektgruppen ein oder aus. Ausgeschaltet bleiben die
  /// Gruppen gespeichert; jedes Projekt trägt dann wieder seine eigene
  /// Farbe.
  Future<void> setProjectGrouping(bool on) async {
    await _repo.exclusive(() async {
      data = await _repo.load();
      data.settings.projectGrouping = on;
      if (data.settings.projectColors) data.assignProjectColors();
      await _repo.saveSettings(data.settings);
    });
    _changed();
  }

  /// Legt eine Projektgruppe an bzw. benennt sie um ([group] trägt ID und
  /// Namen). Gibt die Fehlermeldung zurück, falls der Name nicht passt.
  /// [color] setzt ihre Farbe; ohne Angabe bekommt eine neue Gruppe bei
  /// eingeschalteten Projektfarben automatisch eine.
  Future<String?> upsertGroup(ProjectGroup group, {int? color}) async {
    final error = await _repo.exclusive(() async {
      data = await _repo.load();
      final name = group.name.trim();
      final error = data.validateGroupName(name, id: group.id);
      if (error != null) return error;
      var g = data.groupById(group.id);
      if (g == null) {
        g = ProjectGroup(id: group.id, name: name);
        if (data.settings.projectColors) {
          g.color = data.nextProjectColor(except: g.id);
        }
        data.settings.projectGroups.add(g);
      } else {
        g.name = name;
      }
      if (color != null && color >= 0 && color < projectColorCount) {
        g.color = color;
      }
      await _repo.saveSettings(data.settings);
      return null;
    });
    _changed();
    return error;
  }

  /// Löst die Gruppe [id] auf: Ihre Projekte bleiben und stehen danach ohne
  /// Gruppe (mit ihrer eigenen Farbe).
  Future<void> deleteGroup(String id) async {
    await _repo.exclusive(() async {
      data = await _repo.load();
      data.settings.projectGroups.removeWhere((g) => g.id == id);
      if (data.settings.projectColors) data.assignProjectColors();
      await _repo.saveSettings(data.settings);
    });
    _changed();
  }

  /// Ordnet das Projekt [id] der Gruppe [groupId] zu (`null` = ohne
  /// Gruppe). Neu in einer Gruppe kommt es dort ans Ende.
  Future<void> setProjectGroup(String id, String? groupId) async {
    await _repo.exclusive(() async {
      data = await _repo.load();
      if (!_assignGroup(data, id, groupId)) return;
      await _repo.saveSettings(data.settings);
    });
    _changed();
  }

  /// Ordnet in [data] das Projekt [id] der Gruppe [groupId] zu (`null` =
  /// ohne Gruppe). Gibt zurück, ob sich etwas geändert hat.
  static bool _assignGroup(AppData data, String id, String? groupId) {
    if (data.projectById(id) == null) return false;
    final target = data.groupById(groupId);
    // Über die gespeicherten Gruppen, nicht [AppData.groupOf]: Das gilt
    // auch, während Gruppen ausgeschaltet sind.
    final groups = data.settings.projectGroups;
    final current = groups.where((g) => g.projects.contains(id)).firstOrNull;
    if (current?.id == target?.id) return false;
    for (final g in groups) {
      g.projects.remove(id);
      g.shades.remove(id);
    }
    if (target != null) {
      // Die Schattierung bleibt danach fest, auch wenn andere gehen.
      target.shades[id] = data.nextShade(target);
      target.projects.add(id);
    }
    // Ohne Gruppe braucht es wieder eine eigene Farbe.
    if (data.settings.projectColors) data.assignProjectColors();
    return true;
  }

  /// Zieht das Projekt [id] in die Gruppe [groupId] (`null` = ohne Gruppe)
  /// vor das Projekt [before] (`null` = ans Ende) – Sortieren und
  /// Gruppenwechsel in einem Schritt, für das Ziehen in der Projektliste.
  Future<void> moveProjectTo(String id,
      {required String? groupId, String? before}) async {
    if (data.projectById(id) == null) return;
    // Sofort anzeigen, damit die Zeile nicht kurz zurückspringt. Die Gruppe
    // nur mit sichtbaren Gruppen anfassen: Ausgeschaltet zeigt die Liste
    // keine, und bloßes Sortieren darf die gespeicherte Zuordnung nicht
    // löschen.
    if (data.groups.isNotEmpty) _assignGroup(data, id, groupId);
    _reorder(data, id, before);
    notifyListeners();
    try {
      await _repo.exclusive(() async {
        data = await _repo.load();
        if (data.projectById(id) == null) return;
        if (data.groups.isNotEmpty) _assignGroup(data, id, groupId);
        _reorder(data, id, data.projectById(before)?.id);
        await _repo.saveSettings(data.settings);
        await _repo.saveProjects(data.projects);
      });
    } catch (e) {
      // Nicht gespeichert: den gespeicherten Stand wieder anzeigen.
      debugPrint('Projekt verschieben fehlgeschlagen: $e');
      data = await _repo.load();
    }
    _changed();
  }

  /// Archiviert das Projekt [id] bzw. holt es zurück. Archiviert steht es
  /// nirgends mehr zur Wahl und ist kein Standardprojekt eines Wochentags
  /// mehr; seine Arbeitszeiten – auch eine laufende – bleiben unverändert.
  Future<void> setProjectArchived(String id, bool archived) async {
    await _repo.exclusive(() async {
      data = await _repo.load();
      final s = data.settings;
      if (data.projectById(id) == null || data.isArchived(id) == archived) {
        return;
      }
      // Nur diese eine ID ändern: Die Liste kann IDs von Projekten tragen,
      // die ein anderes Gerät archiviert hat und die hier noch nicht
      // angekommen sind. Als Standardprojekt eines Wochentags bleibt es
      // eingetragen (wirkt archiviert nicht, [AppData.dayProjectId]) – so
      // stellt Zurückholen alles wieder her.
      final ids = {...s.archivedProjects};
      archived ? ids.add(id) : ids.remove(id);
      s.archivedProjects = ids.toList()..sort();
      await _repo.saveSettings(s);
    });
    _changed();
  }

  /// Setzt das Stundenbudget des Projekts [id] in Minuten (`null` = keins).
  Future<void> setProjectBudget(String id, int? minutes) async {
    await _repo.exclusive(() async {
      data = await _repo.load();
      if (data.projectById(id) == null) return;
      final budgets = data.settings.projectBudgets;
      minutes == null ? budgets.remove(id) : budgets[id] = minutes;
      await _repo.saveSettings(data.settings);
    });
    _changed();
    // Kurz vor dem Limit wird benachrichtigt.
    if (minutes != null) {
      await NotificationService.instance.requestPermission();
    }
    await _syncNotification();
  }

  /// Verschiebt das nicht archivierte Projekt an Position [oldIndex] von
  /// [AppData.activeProjects] an [newIndex] (gezählt nach dem Herausnehmen)
  /// und speichert die Reihenfolge ([Settings.projectOrder]). Mit [within]
  /// zählen die Positionen in dieser Liste – einem Abschnitt der
  /// Projektliste ([AppData.projectSections]).
  Future<void> moveProject(int oldIndex, int newIndex,
      {List<Project>? within}) async {
    final list = within ?? data.activeProjects;
    if (oldIndex < 0 || oldIndex >= list.length) return;
    // Unter der Sperre wird frisch geladen; hat z. B. ein anderer Tab
    // inzwischen ein Projekt angelegt, stimmen die Indizes nicht mehr. Daher
    // über IDs: vor das Projekt, das jetzt an [newIndex] folgt.
    final id = list[oldIndex].id;
    final rest = [for (final p in list) if (p.id != id) p.id];
    final before = newIndex >= 0 && newIndex < rest.length ? rest[newIndex] : null;
    // Sofort anzeigen, damit die Zeile nicht kurz zurückspringt.
    _reorder(data, id, before);
    notifyListeners();
    try {
      await _repo.exclusive(() async {
        data = await _repo.load();
        _reorder(data, id, before);
        await _repo.saveSettings(data.settings);
        await _repo.saveProjects(data.projects);
      });
    } catch (e) {
      // Nicht gespeichert: den gespeicherten Stand wieder anzeigen.
      debugPrint('Projekt verschieben fehlgeschlagen: $e');
      data = await _repo.load();
    }
    _changed();
  }

  /// Setzt das Projekt [id] vor das Projekt [before] (`null` = ans Ende) und
  /// schreibt die Reihenfolge fest.
  static void _reorder(AppData data, String id, String? before) {
    final list = data.projects;
    final from = list.indexWhere((p) => p.id == id);
    if (from < 0) return;
    final p = list.removeAt(from);
    final to = before == null ? -1 : list.indexWhere((p) => p.id == before);
    list.insert(to < 0 ? list.length : to, p);
    data.settings.projectOrder = [for (final p in list) p.id];
  }

  /// Löscht ein Projekt. Darauf gebuchte Arbeitszeiten bleiben unverändert
  /// und zählen damit zum Standardprojekt (siehe [AppData.projectById]).
  /// Mit [writeNotes] wird ihnen vorher der Projektname in die Notiz
  /// geschrieben (siehe [AppData.writeProjectNotes]). Gibt zurück, bei wie
  /// vielen das nicht ging, weil ihre Notiz schon zu lang ist.
  Future<int> deleteProject(String id, {bool writeNotes = false}) async {
    final skipped = await _repo.exclusive(() async {
      data = await _repo.load();
      var skipped = 0;
      if (writeNotes) {
        final r = data.writeProjectNotes(only: id);
        skipped = r.skipped;
        if (r.changed > 0) await _repo.saveSessions(data.sessions);
      }
      data.projects.removeWhere((p) => p.id == id);
      await _repo.saveProjects(data.projects);
      // Kein Standardprojekt eines Wochentags mehr. In der Reihenfolge
      // ([Settings.projectOrder]) bleibt die ID stehen – sie stört nicht,
      // und neu geschrieben überschriebe die Reihenfolge ein gleichzeitiges
      // Umsortieren auf einem anderen Gerät.
      // Ebenso nicht mehr im Archiv.
      final weekdays = data.settings.weekdayProjects;
      final archive = data.settings.archivedProjects;
      if (weekdays.containsValue(id) || archive.contains(id)) {
        weekdays.removeWhere((_, p) => p == id);
        data.settings.archivedProjects = [
          for (final p in archive) if (p != id) p,
        ];
        await _repo.saveSettings(data.settings);
      }
      return skipped;
    });
    _changed();
    return skipped;
  }

  /// Schaltet das Buchen auf Projekte aus. Projekte und Buchungen bleiben
  /// gespeichert; mit [writeNotes] wird zusätzlich bei jeder Arbeitszeit der
  /// Projektname in die Notiz geschrieben (siehe
  /// [AppData.writeProjectNotes]). Gibt zurück, bei wie vielen das nicht
  /// ging, weil ihre Notiz schon zu lang ist.
  Future<int> disableProjectBooking({bool writeNotes = false}) async {
    var skipped = 0;
    if (writeNotes) {
      skipped = await _repo.exclusive(() async {
        data = await _repo.load();
        final r = data.writeProjectNotes();
        if (r.changed > 0) await _repo.saveSessions(data.sessions);
        return r.skipped;
      });
    }
    await updateSettings((s) => s.projectBooking = false);
    return skipped;
  }

  /// Benennt das Standardprojekt um. Gibt die Fehlermeldung zurück, falls
  /// der Name nicht passt.
  Future<String?> renameDefaultProject(String name) async {
    // Wie [upsertProject]: unter der Sperre auf frisch geladenen Daten
    // prüfen – sonst rutschte ein eben anderswo vergebener Name durch.
    final error = await _repo.exclusive(() async {
      data = await _repo.load();
      final error = data.validateProjectName(name, id: null);
      if (error != null) return error;
      data.settings.defaultProjectName = name.trim();
      await _repo.saveSettings(data.settings);
      return null;
    });
    _changed();
    return error;
  }

  /// „Feierabend“: laufende Arbeitszeit beenden und für heute als erledigt
  /// markieren (wie die Feierabend-Aktion der Android-Benachrichtigung).
  Future<void> finishDay() async {
    _userActions++;
    await _repo.exclusive(() async {
      data = await _repo.load();
      now = DateTime.now();
      var changed = await _autoBreakLocked();
      if (data.running != null) {
        Repository.toggle(data, now);
        changed = true;
      }
      if (changed) await _repo.saveSessions(data.sessions);
      await _repo.markStopped(now);
      // Eine laufende automatische Pause nicht mehr fortsetzen.
      await _repo.saveAutoBreakStep(now, AutoBreakStep.done);
      stoppedToday = true;
    });
    _changed();
    await _syncNotification();
  }

  DateTime? _forgottenSnooze;

  /// Läuft die Zeit womöglich nur noch, weil das Ausstempeln vergessen wurde?
  /// (siehe [forgottenStop])
  ///
  /// Kurz nach dem Programmstart zählt eine Arbeitszeit von einem früheren
  /// Tag erst, wenn der Sync verbunden ist: Oft wurde sie längst auf einem
  /// anderen Gerät beendet (siehe [waitForStaleRunningSync]).
  ForgottenStop? get forgotten {
    final running = data.running;
    if (running != null &&
        sync.enabled &&
        sync.status != SyncStatus.online &&
        dayOf(running.start).isBefore(dayOf(now)) &&
        now.difference(_createdAt) < const Duration(minutes: 1)) {
      return null;
    }
    return forgottenStop(calc, snoozedUntil: _forgottenSnooze);
  }

  final DateTime _createdAt = DateTime.now();

  /// „Läuft noch“: vorerst nicht mehr fragen.
  Future<void> snoozeForgotten() async {
    final until = DateTime.now().add(forgottenSnooze);
    _forgottenSnooze = until;
    await _repo.saveForgottenSnooze(until);
    notifyListeners();
    await _syncNotification();
  }

  /// Beendet die laufende Arbeitszeit [sessionId] nachträglich um [end] –
  /// Feierabend, falls das heute war. Läuft inzwischen eine andere oder passt
  /// das Ende nicht, wird nichts geändert und die Fehlermeldung
  /// zurückgegeben.
  Future<String?> finishAt(String sessionId, DateTime end) async {
    _userActions++;
    final error = await _repo.exclusive(() async {
      data = await _repo.load();
      now = DateTime.now();
      if (await _autoBreakLocked()) await _repo.saveSessions(data.sessions);
      final running = data.running;
      if (running == null || running.id != sessionId) {
        return 'Die Arbeitszeiten wurden inzwischen geändert.';
      }
      if (end.isAfter(now)) return 'Das Ende liegt in der Zukunft.';
      if (!end.isAfter(running.start)) {
        return 'Das Ende muss nach ${formatTime(running.start)} liegen '
            '(Beginn der Arbeitszeit).';
      }
      running.end = end;
      await _repo.saveSessions(data.sessions);
      if (dayOf(end) == dayOf(now)) {
        await _repo.markStopped(now);
        await _repo.saveAutoBreakStep(now, AutoBreakStep.done);
        stoppedToday = true;
      }
      return null;
    });
    _changed();
    if (error == null) await _syncNotification();
    return error;
  }

  /// Speichert eine neue oder bearbeitete Arbeitszeit, falls sie zu den
  /// aktuellen Daten passt (siehe [validateSession]) – geprüft unter der
  /// Sperre, nachdem frisch geladen wurde. Gibt sonst die Fehlermeldung
  /// zurück.
  ///
  /// [more] sind weitere, direkt anschließende Abschnitte, wenn die
  /// Arbeitszeit auf mehrere Projekte aufgeteilt wurde (siehe
  /// `splitSession`): Sie werden einzeln geprüft und nur gemeinsam mit
  /// [session] gespeichert.
  Future<String?> upsertSession(
    WorkSession session, {
    WorkSession? original,
    List<WorkSession> more = const [],
  }) async {
    final error = await _repo.exclusive(() async {
      data = await _repo.load();
      now = DateTime.now();
      // Wird auf Projekte gebucht, gehen überschneidende Arbeitszeiten
      // desselben Projekts in einem Block auf (siehe [mergeSameProject]).
      // Die gespeicherte Fassung von [session] selbst geht dabei nicht auf
      // (gleiche ID), sie wird ersetzt.
      final absorbed = mergeSameProject(data, session, now);
      data.sessions.removeWhere(absorbed.contains);
      final error = validateSession(data, session, now, original: original);
      if (error != null) {
        // Nichts halb Zusammengefasstes behalten.
        if (absorbed.isNotEmpty) data = await _repo.load();
        return error;
      }
      final i = data.sessions.indexWhere((s) => s.id == session.id);
      if (i >= 0) {
        data.sessions[i] = session;
      } else {
        data.sessions.add(session);
      }
      // Erst nach dem ersten Abschnitt prüfen: Vorher stünde noch die
      // ungeteilte (evtl. laufende) Arbeitszeit im Weg.
      // Jeder Abschnitt fasst gegen den Stand samt der vorigen Abschnitte
      // zusammen – so kann keine Arbeitszeit in zwei Abschnitten aufgehen.
      for (final s in more) {
        data.sessions.removeWhere(mergeSameProject(data, s, now).contains);
        final error = validateSession(data, s, now);
        if (error != null) {
          // Nichts halb Aufgeteiltes behalten.
          data = await _repo.load();
          return error;
        }
        data.sessions.add(s);
      }
      data.sessions.sort((a, b) => a.start.compareTo(b.start));
      await _repo.saveSessions(data.sessions);
      return null;
    });
    _changed();
    if (error == null) await _syncNotification();
    return error;
  }

  /// Erfasst [times] für jeden Tag von [from] bis [to] nach, an dem noch
  /// nichts erfasst ist (siehe [planBulkEntry]). [expected] sind die Tage,
  /// die der Dialog zeigte – ergibt der frische Stand andere, wird nichts
  /// gespeichert. Gibt sonst die Fehlermeldung zurück.
  Future<String?> addBulk(
    DateTime from,
    DateTime to,
    BulkTimes times, {
    required bool onlyWorkdays,
    required List<DateTime> expected,
  }) async {
    final error = await _repo.exclusive(() async {
      data = await _repo.load();
      now = DateTime.now();
      final error = times.validate() ?? validateBulkRange(from, to);
      if (error != null) return error;
      final plan = planBulkEntry(BalanceCalculator(data, now), from, to, times,
          onlyWorkdays: onlyWorkdays);
      if (!listEquals(plan.days, expected)) {
        return 'Die Arbeitszeiten wurden inzwischen geändert. '
            'Bitte erneut prüfen.';
      }
      if (plan.sessions.isEmpty) return 'Es gibt keinen Tag zum Erfassen.';
      for (final s in plan.sessions) {
        final error = validateSession(data, s, now);
        if (error != null) {
          // Nichts halb Erfasstes behalten.
          data = await _repo.load();
          return '${formatDateShort(s.start)}: $error';
        }
        data.sessions.add(s);
      }
      data.sessions.sort((a, b) => a.start.compareTo(b.start));
      await _repo.saveSessions(data.sessions);
      return null;
    });
    _changed();
    if (error == null) await _syncNotification();
    return error;
  }

  Future<void> deleteSession(String id) async {
    await _repo.exclusive(() async {
      data = await _repo.load();
      data.sessions.removeWhere((s) => s.id == id);
      await _repo.saveSessions(data.sessions);
    });
    _changed();
    await _syncNotification();
  }

  /// Trägt nachträglich die Pause [from] bis [to] ein (siehe
  /// [insertBreak]) – unter der Sperre auf frisch geladenen Daten.
  /// [expected] sind die Arbeitszeiten des Tages, wie sie in der Vorschau
  /// bestätigt wurden: Käme inzwischen etwas anderes heraus, wird nicht
  /// gespeichert. Gibt sonst die Fehlermeldung zurück.
  Future<String?> addBreak(
    DateTime from,
    DateTime to, {
    required List<WorkSession> expected,
  }) async {
    final error = await _repo.exclusive(() async {
      data = await _repo.load();
      now = DateTime.now();
      final error = validateBreak(from, to, now);
      if (error != null) return error;
      final result = insertBreak(data.sessions, from, to);
      if (result == null) return 'In dieser Zeit liegt keine Arbeitszeit.';
      final day = sessionsOn(result, from, now);
      if (day.length != expected.length ||
          [
            for (var i = 0; i < day.length; i++)
              day[i].start != expected[i].start ||
                  day[i].end != expected[i].end
          ].contains(true)) {
        return 'Die Arbeitszeiten wurden inzwischen geändert. '
            'Bitte erneut prüfen.';
      }
      data.sessions
        ..clear()
        ..addAll(result);
      await _repo.saveSessions(data.sessions);
      return null;
    });
    _changed();
    if (error == null) await _syncNotification();
    return error;
  }

  /// Pause zwischen zwei Arbeitszeiten löschen und beide zusammenfassen.
  /// Legt die Pause zwischen zwei Arbeitszeiten auf [from] bis [to] (siehe
  /// [movePause]). [expectedFrom]/[expectedTo] ist die Pause, wie sie der
  /// Dialog zeigte – wurde sie inzwischen geändert, wird nichts gespeichert.
  Future<String?> movePauseTo(
    String beforeId,
    String afterId,
    DateTime from,
    DateTime to, {
    required DateTime expectedFrom,
    required DateTime expectedTo,
  }) async {
    final error = await _repo.exclusive(() async {
      data = await _repo.load();
      now = DateTime.now();
      final before = data.sessions.where((s) => s.id == beforeId).firstOrNull;
      final after = data.sessions.where((s) => s.id == afterId).firstOrNull;
      if (before == null ||
          after == null ||
          before.end?.isAtSameMomentAs(expectedFrom) != true ||
          !after.start.isAtSameMomentAs(expectedTo)) {
        return 'Die Arbeitszeiten wurden inzwischen geändert. '
            'Bitte erneut prüfen.';
      }
      final error = validatePauseMove(before, after, from, to, now);
      if (error != null) return error;
      before.end = from;
      after.start = to;
      await _repo.saveSessions(data.sessions);
      return null;
    });
    _changed();
    if (error == null) await _syncNotification();
    return error;
  }

  /// Legt den Beginn der laufenden Pause auf [start]: Die Arbeitszeit
  /// [sessionId] (siehe [pausedAfter]) endet dann dort. [expectedEnd] ist
  /// ihr Ende, wie es angezeigt wurde – hat sich inzwischen etwas geändert
  /// (anderes Ende, wieder gestartet), wird nichts gespeichert.
  Future<String?> setPauseStart(String sessionId, DateTime start,
      {required DateTime expectedEnd}) async {
    final error = await _repo.exclusive(() async {
      data = await _repo.load();
      now = DateTime.now();
      final last = pausedAfter(data.sessions, now);
      if (last == null ||
          last.id != sessionId ||
          !last.end!.isAtSameMomentAs(expectedEnd)) {
        return 'Die Arbeitszeiten wurden inzwischen geändert.';
      }
      final error = validatePauseStart(last, start, now);
      if (error != null) return error;
      last.end = start;
      await _repo.saveSessions(data.sessions);
      return null;
    });
    _changed();
    if (error == null) await _syncNotification();
    return error;
  }

  Future<void> deletePause(String beforeId, String afterId) async {
    final ok = await _repo.exclusive(() async {
      // Frisch laden, falls die Benachrichtigung den Zustand geändert hat.
      data = await _repo.load();
      if (!Repository.mergeSessions(data, beforeId, afterId)) return false;
      await _repo.saveSessions(data.sessions);
      return true;
    });
    if (!ok) return;
    _changed();
    await _syncNotification();
  }

  /// Speichert eine Abwesenheit; überschneidende werden aufgeteilt bzw.
  /// gekürzt (siehe [fitAbsence]).
  ///
  /// Ferien/Schließzeiten ([Absence.isClosure]) liegen getrennt davon: Sie
  /// verdrängen nichts und dürfen sich mit allem überschneiden.
  Future<void> upsertAbsence(Absence absence) async {
    await _repo.exclusive(() async {
      data = await _repo.load();
      // Wurde die Art geändert, liegt der Eintrag noch in der anderen Liste.
      final wasAbsence = data.absences.any((a) => a.id == absence.id);
      final wasClosure = data.closures.any((a) => a.id == absence.id);
      data.closures.removeWhere((a) => a.id == absence.id);
      if (absence.isClosure) {
        data.absences.removeWhere((a) => a.id == absence.id);
        data.closures
          ..add(absence)
          ..sort((a, b) => b.from.compareTo(a.from));
      } else {
        final list = fitAbsence(data.absences, absence);
        data.absences
          ..clear()
          ..addAll(list);
      }
      if (wasAbsence || !absence.isClosure) {
        await _repo.saveAbsences(data.absences);
      }
      if (wasClosure || absence.isClosure) {
        await _repo.saveClosures(data.closures);
      }
    });
    _changed();
  }

  Future<void> deleteAbsence(String id) async {
    await _repo.exclusive(() async {
      data = await _repo.load();
      if (data.closures.any((a) => a.id == id)) {
        data.closures.removeWhere((a) => a.id == id);
        await _repo.saveClosures(data.closures);
      } else {
        data.absences.removeWhere((a) => a.id == id);
        await _repo.saveAbsences(data.absences);
      }
    });
    _changed();
  }

  /// Tag, an dem die automatische Pause erledigt ist – spart das minütliche
  /// Nachsehen für den Rest des Tages.
  DateTime? _autoBreakDoneDay;
  bool _autoBreakChecking = false;

  /// Automatische Pause beginnen bzw. beenden, falls fällig (siehe
  /// [applyAutoBreak]). Läuft minütlich und nach dem Laden.
  ///
  /// Geprüft wird zuerst auf den Daten im Speicher (die regelmäßig und beim
  /// Sync aktualisiert werden); frisch geladen wird nur, wenn etwas zu tun
  /// ist – sonst lüde z. B. ein Tag ohne Arbeit über die Pausenzeit bis
  /// Mitternacht jede Minute alles neu.
  Future<void> checkAutoBreak() async {
    final s = data.settings;
    final t = DateTime.now();
    if (!s.autoBreak ||
        _autoBreakChecking ||
        _autoBreakDoneDay == dayOf(t) ||
        t.isBefore(autoBreakWindow(s, t).$1)) {
      return;
    }
    _autoBreakChecking = true;
    try {
      if (!autoBreakPending(data, t, await _repo.loadAutoBreakStep(t))) {
        return;
      }
      final changed = await _repo.exclusive(() async {
        data = await _repo.load();
        now = DateTime.now();
        final changed = await _autoBreakLocked();
        if (changed) await _repo.saveSessions(data.sessions);
        return changed;
      });
      if (!changed) return;
      _changed();
      await _syncNotification();
    } finally {
      _autoBreakChecking = false;
    }
  }

  /// Wendet die automatische Pause auf die frisch geladenen [data] zu [now]
  /// an (unter der Sperre). Speichert den Stand, nicht die Arbeitszeiten;
  /// gibt `true` zurück, wenn sich diese geändert haben.
  Future<bool> _autoBreakLocked() async {
    if (!data.settings.autoBreak) return false;
    final step = await _repo.loadAutoBreakStep(now);
    final r = applyAutoBreak(data, now, step,
        stoppedToday: await _repo.stoppedOn(now));
    if (r.step != step) await _repo.saveAutoBreakStep(now, r.step);
    if (r.step == AutoBreakStep.done) _autoBreakDoneDay = dayOf(now);
    return r.changed;
  }

  /// Ändert die Einstellungen. Ändert sich dabei eine Einstellung, die das
  /// Stundenkonto bestimmt ([Settings.periodFields]), gilt sie erst ab heute:
  /// Die bisherigen Werte bleiben für die Tage bis gestern gespeichert (siehe
  /// [Settings.periods]). Gibt dann `true` zurück – mit
  /// [applySettingsRetroactively] lässt sich das aufheben.
  ///
  /// Das Arbeitszeitmodell ([Settings.workTimeFields]) wird stattdessen mit
  /// [saveWorkTimeModel] ab einem gewählten Tag geändert.
  Future<bool> updateSettings(void Function(Settings s) change) async {
    final kept = await _repo.exclusive(() async {
      data = await _repo.load();
      final s = data.settings;
      final before = s.periodValues();
      final autoBreakBefore = s.autoBreak;
      final windowBefore = (s.autoBreakMinutes, s.autoBreakLength);
      change(s);
      // Erst ab jetzt automatisch pausieren: Liegt der Pausenbeginn heute
      // schon zurück (eingeschaltet oder verschoben), wird die Pause nicht
      // nachträglich eingefügt. Eine laufende Pause wird weiterhin
      // fortgesetzt (ggf. zum neuen Ende).
      final t = DateTime.now();
      if (s.autoBreak && !t.isBefore(autoBreakWindow(s, t).$1)) {
        if (!autoBreakBefore ||
            (windowBefore != (s.autoBreakMinutes, s.autoBreakLength) &&
                await _repo.loadAutoBreakStep(t) == AutoBreakStep.none)) {
          await _repo.saveAutoBreakStep(t, AutoBreakStep.done);
        }
      }
      _autoBreakDoneDay = null;
      final today = dayOf(DateTime.now());
      var kept = false;
      final after = s.periodValues();
      final changed = {
        for (final f in Settings.periodFields)
          if (!_sameValues({f: before[f]}, {f: after[f]})) f: after[f],
      };
      if (changed.isNotEmpty) {
        // In allen betroffenen Zeiträumen ändern – auch in einem schon
        // eingetragenen künftigen Arbeitszeitmodell.
        s.setPeriodValues(before);
        // Nur der Hauptschalter der Hinweise nach dem Arbeitszeitgesetz
        // geändert, ohne dass sich am Pausenabzug etwas ändert: ab heute,
        // aber ohne Nachfrage – am Stundenkonto ändert sich nichts.
        final deductsBefore = before['labourLaw'] == true &&
            before['labourLawDeductBreaks'] == true;
        final deductsAfter = after['labourLaw'] == true &&
            after['labourLawDeductBreaks'] == true;
        final noBalanceChange = deductsBefore == deductsAfter &&
            changed.keys.every(
                (f) => f == 'labourLaw' || f == 'labourLawDeductBreaks');
        if (noBalanceChange) {
          s.applyPeriodValues(changed,
              from: s.startDate.isBefore(today) ? today : null);
        } else if (s.startDate.isBefore(today)) {
          // Ab heute; rückwirkend dann bis dahin, wo die bisherigen Werte
          // gelten.
          kept = true;
          // Wirkt der Pausenabzug neu, braucht er rückwirkend auch den
          // Hauptschalter: Der wurde womöglich eben erst ab heute
          // eingeschaltet, davor ist er aus.
          _lastPeriodChange = {
            ...changed,
            if (deductsAfter && !deductsBefore) ...{
              'labourLaw': true,
              'labourLawDeductBreaks': true,
            },
          };
          _lastPeriodChangeFrom = s.sameValuesSince(today,
              {for (final f in changed.keys) f: before[f]});
          s.applyPeriodValues(changed, from: today);
        } else {
          s.applyPeriodValues(changed);
        }
      }
      await _repo.saveSettings(s);
      return kept;
    });
    _changed();
    if (data.settings.showNotification ||
        data.settings.reminderMinutes != null ||
        data.settings.targetReminder ||
        data.settings.weekTargetReminder ||
        data.settings.breakReminder) {
      await NotificationService.instance.requestPermission();
    }
    await _syncNotification();
    await checkAutoBreak();
    return kept;
  }

  static bool _sameValues(Map<String, dynamic> a, Map<String, dynamic> b) =>
      jsonEncode(a) == jsonEncode(b);

  /// Zuletzt mit [updateSettings] ab heute geänderte Werte.
  Map<String, dynamic>? _lastPeriodChange;

  /// Seit wann die mit [_lastPeriodChange] ersetzten Werte galten (`null` =
  /// seit Erfassungsbeginn).
  DateTime? _lastPeriodChangeFrom;

  /// Die zuletzt geänderten Berechnungs-Einstellungen sollen doch auch für
  /// die Vergangenheit gelten – so weit zurück, wie die bisherigen Werte
  /// galten; frühere Wechsel (z. B. des Bundeslands) bleiben.
  Future<void> applySettingsRetroactively() async {
    final changed = _lastPeriodChange;
    if (changed == null) return;
    final from = _lastPeriodChangeFrom;
    _lastPeriodChange = null;
    await _repo.exclusive(() async {
      data = await _repo.load();
      data.settings.applyPeriodValues(changed, from: from);
      await _repo.saveSettings(data.settings);
    });
    _changed();
  }

  /// Speichert das Arbeitszeitmodell [values] ([Settings.workTimeFields]) ab
  /// [from] (`null` = seit Erfassungsbeginn) bis zum nächsten Modell. Wird
  /// dabei das Modell [old] bearbeitet und verschoben, gilt an seinem
  /// bisherigen Beginn wieder das vorige Modell.
  Future<void> saveWorkTimeModel(DateTime? from, Map<String, dynamic> values,
      {WorkTimeModel? old}) async {
    await _repo.exclusive(() async {
      data = await _repo.load();
      final s = data.settings;
      if (old?.from case final oldFrom? when oldFrom != from) {
        s.removeWorkTimeModel(oldFrom);
      }
      s.putWorkTimeModel(from, values);
      await _repo.saveSettings(s);
    });
    _changed();
    await _syncNotification();
  }

  /// Entfernt das Arbeitszeitmodell ab [from]; dort gilt das vorige weiter.
  Future<void> deleteWorkTimeModel(DateTime from) async {
    await _repo.exclusive(() async {
      data = await _repo.load();
      data.settings.removeWorkTimeModel(from);
      await _repo.saveSettings(data.settings);
    });
    _changed();
    await _syncNotification();
  }

  /// Darstellung des Tray-Symbols (nur dieses Gerät); beim Start mit
  /// [loadDeviceSettings] geladen.
  TrayIconStyle trayIconStyle = TrayIconStyle.color;

  Future<void> loadDeviceSettings() async {
    trayIconStyle = await _repo.loadTrayIconStyle();
    absenceSort = await _repo.loadAbsenceSort();
    absenceYearView = await _repo.loadAbsenceYearView();
    await _migrateVacationDays();
    themeMode = await _repo.loadThemeMode();
    backgroundSync = await _repo.loadBackgroundSync();
    animatedStatusIcon = await _repo.loadAnimatedStatusIcon();
    cloudBackup = await _repo.loadCloudBackup();
    absenceCalendar = await _repo.loadAbsenceCalendar();
    _forgottenSnooze = await _repo.loadForgottenSnooze();
    _deviceSettingsLoaded = true;
    await _updateBackgroundSync();
    unawaited(_updateAbsenceCalendar());
    if (PresenceService.instance.supported) {
      presence = await _repo.loadPresence();
      // Zone und WLAN-Beobachtung auffrischen (Android vergisst sie z. B.,
      // wenn der Standort zwischendurch ausgeschaltet war).
      if (!presence.isEmpty) unawaited(PresenceService.instance.apply(presence));
    }
  }

  /// iOS meldet der laufenden App, dass der Arbeitsort betreten ([enter])
  /// oder verlassen wurde: je nach Einstellung starten bzw. beenden oder
  /// nachfragen – entschieden auf frisch geladenen Daten.
  Future<void> presenceEvent(bool enter) async {
    await reload();
    // Kurz nach dem Start sind die Geräte-Einstellungen noch nicht geladen.
    presence = await _repo.loadPresence();
    final outcome =
        presenceOutcome(presence, enter: enter, running: data.running != null);
    if (outcome == PresenceOutcome.act) {
      if (enter) {
        await toggle(to: true);
      } else {
        await finishDay();
      }
    }
    await NotificationService.instance.showPresence(outcome, enter: enter);
  }

  /// Arbeitsort und Arbeits-WLAN (nur dieses Gerät, Android und iOS); beim Start
  /// mit [loadDeviceSettings] geladen.
  PresenceConfig presence = PresenceConfig();

  /// Speichert [config] und richtet Zone bzw. WLAN-Beobachtung passend ein.
  /// Liefert eine Fehlermeldung, falls das nicht gelang (gespeichert ist
  /// die Einstellung trotzdem), sonst `null`.
  Future<String?> setPresence(PresenceConfig config) async {
    presence = config;
    await _repo.savePresence(config);
    notifyListeners();
    return PresenceService.instance.apply(config);
  }

  /// Hell, dunkel oder wie das System (nur dieses Gerät; Standard: System).
  ThemeMode themeMode = ThemeMode.system;

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    await _repo.saveThemeMode(mode);
    notifyListeners();
  }

  /// Sync im Hintergrund erlaubt (nur dieses Gerät, Android; Standard: an).
  /// Wirkt nur bei eingerichtetem Sync.
  bool backgroundSync = true;
  bool _deviceSettingsLoaded = false;

  /// Zuletzt an die native Seite gemeldeter Zustand.
  bool? _backgroundSyncActive;

  Future<void> setBackgroundSync(bool enabled) async {
    backgroundSync = enabled;
    await _repo.saveBackgroundSync(enabled);
    notifyListeners();
    await _updateBackgroundSync();
  }

  /// Drehendes Symbol in der Statusleiste, solange die Zeit läuft (nur
  /// dieses Gerät, Android; Standard: aus). Die Animation lässt Android die
  /// Statusleiste dauerhaft neu zeichnen und kostet spürbar Leistung und Akku.
  bool animatedStatusIcon = false;

  Future<void> setAnimatedStatusIcon(bool enabled) async {
    animatedStatusIcon = enabled;
    await _repo.saveAnimatedStatusIcon(enabled);
    notifyListeners();
    // Die native Benachrichtigung liest die Einstellung beim Aktualisieren.
    await _syncNotification();
  }

  /// Darf Android die Daten mit der Gerätesicherung ins Google-Konto
  /// übertragen (nur Android)?
  bool cloudBackup = false;

  Future<void> setCloudBackup(bool enabled) async {
    cloudBackup = enabled;
    await _repo.saveCloudBackup(enabled);
    notifyListeners();
  }

  /// Kalender „Abwesenheiten“ auf dem Gerät, den z. B. Google Kalender mit
  /// anzeigt (nur dieses Gerät, Android); `null` = aus.
  AbsenceCalendarConfig? absenceCalendar;

  /// Warum der Kalender zuletzt nicht aktualisiert werden konnte.
  String? absenceCalendarError;

  /// Zuletzt übergebene Termine (JSON, `'null'` = kein Kalender); `null`,
  /// wenn das nicht gelang und nachzuholen ist.
  String? _calendarSent = 'null';

  /// Schaltet den Kalender mit [config] ein bzw. aus (`null`). Liefert eine
  /// Fehlermeldung, falls er sich nicht aktualisieren ließ.
  Future<String?> setAbsenceCalendar(AbsenceCalendarConfig? config) async {
    absenceCalendar = config;
    await _repo.saveAbsenceCalendar(config);
    notifyListeners();
    await _updateAbsenceCalendar();
    return absenceCalendarError;
  }

  /// Gleicht den Kalender ab, falls sich die Termine geändert haben – nach
  /// jeder Änderung und einmal nach dem Programmstart.
  Future<void> _updateAbsenceCalendar() async {
    if (!_deviceSettingsLoaded || !AbsenceCalendarService.instance.supported) {
      return;
    }
    final config = absenceCalendar;
    final events = config == null ? null : absenceCalendarEvents(data, config);
    final json = jsonEncode(events);
    if (json == _calendarSent) return;
    _calendarSent = json;
    final error = await AbsenceCalendarService.instance.apply(events);
    // Inzwischen gab es einen neueren Stand: Dessen Ergebnis zählt.
    if (_calendarSent != json) return;
    if (error != null) _calendarSent = null;
    if (error == absenceCalendarError) return;
    absenceCalendarError = error;
    notifyListeners();
  }

  Future<void> _updateBackgroundSync() async {
    if (!_deviceSettingsLoaded) return;
    final active = backgroundSync && sync.enabled;
    if (active == _backgroundSyncActive) return;
    _backgroundSyncActive = active;
    await NotificationService.instance.setBackgroundSync(active);
  }

  Future<void> setTrayIconStyle(TrayIconStyle style) async {
    trayIconStyle = style;
    await _repo.saveTrayIconStyle(style);
    notifyListeners();
  }

  /// Reihenfolge der Abwesenheiten in der Liste (nur dieses Gerät); beim
  /// Start mit [loadDeviceSettings] geladen.
  AbsenceSort absenceSort = AbsenceSort.newest;

  Future<void> setAbsenceSort(AbsenceSort sort) async {
    absenceSort = sort;
    notifyListeners();
    await _repo.saveAbsenceSort(sort);
  }

  /// Name im Kopf des PDF-Monatsberichts (nur dieses Gerät).
  Future<String> loadReportName() => _repo.loadReportName();

  Future<void> saveReportName(String name) => _repo.saveReportName(name);

  /// Abwesenheiten als Jahresansicht statt Liste (nur dieses Gerät); beim
  /// Start mit [loadDeviceSettings] geladen.
  bool absenceYearView = true;

  Future<void> setAbsenceYearView(bool yearView) async {
    absenceYearView = yearView;
    notifyListeners();
    await _repo.saveAbsenceYearView(yearView);
  }

  /// Übernimmt den Urlaubsanspruch früherer Versionen (nur dieses Gerät)
  /// einmalig in die synchronisierten Einstellungen – ab dem Jahr des
  /// Erfassungsbeginns, sofern dort noch keiner eingetragen ist. Mit Sync
  /// erst nach dem ersten vollständigen Abgleich: Hat ein anderes Gerät den
  /// Anspruch schon eingetragen, gilt dessen Wert.
  Future<void> _migrateVacationDays() async {
    if (await _repo.loadLegacyVacationDays() == null) return;
    // Der Sync lädt seinen Stand gerade erst ([SyncService.start]) – ob er
    // eingerichtet ist, steht im Speicher.
    if (await _repo.loadSyncState() != null &&
        sync.status != SyncStatus.online) {
      if (_vacationMigrationWaiting) return;
      _vacationMigrationWaiting = true;
      // Erst online – oder ausgeschaltet, nachdem er schon lief.
      var seenEnabled = sync.enabled;
      void check() {
        seenEnabled |= sync.enabled;
        final off = seenEnabled && !sync.enabled;
        if (sync.status != SyncStatus.online && !off) return;
        sync.removeListener(check);
        _vacationMigrationWaiting = false;
        unawaited(_migrateVacationDaysNow());
      }

      sync.addListener(check);
      return;
    }
    await _migrateVacationDaysNow();
  }

  bool _vacationMigrationWaiting = false;

  Future<void> _migrateVacationDaysNow() async {
    final legacy = await _repo.loadLegacyVacationDays();
    if (legacy == null) return;
    await _repo.exclusive(() async {
      data = await _repo.load();
      final s = data.settings;
      if (s.vacationEntitlement.isEmpty) {
        s.setVacationDaysFrom(s.startDate.year, legacy.toDouble());
        await _repo.saveSettings(s);
      }
      await _repo.removeLegacyVacationDays();
    });
    _changed();
  }

  /// Urlaubsanspruch ab [year] (bis zum nächsten späteren Eintrag).
  Future<void> setVacationDays(int year, double days) =>
      updateSettings((s) => s.setVacationDaysFrom(year, days.clamp(0, 365)));

  /// Übertrag ins Jahr [year] von Hand festlegen; `null` = berechnen.
  Future<void> setVacationCarryOver(int year, double? days) =>
      updateSettings((s) {
        final m = {...s.vacationCarryOver};
        if (days == null) {
          m.remove(year);
        } else {
          m[year] = days;
        }
        s.vacationCarryOver = m;
      });

  /// Verfallstag des Übertrags (`MM-DD`, leer = verfällt nicht).
  Future<void> setVacationExpiry(String expiry) =>
      updateSettings((s) => s.vacationExpiry = expiry);

  /// Zeiterfassung beim Programmstart beginnen (nur dieses Gerät).
  Future<AutoTrack> autoTrack() => _repo.loadAutoTrack();

  Future<void> setAutoTrack(AutoTrack mode) async {
    await _repo.saveAutoTrack(mode);
    notifyListeners();
  }

  /// Spätester automatischer Start an Arbeitstagen (Minuten nach
  /// Mitternacht, `null` = ohne Begrenzung; nur dieses Gerät).
  Future<int?> autoTrackUntil() => _repo.loadAutoTrackUntil();

  Future<void> setAutoTrackUntil(int? minutes) async {
    await _repo.saveAutoTrackUntil(minutes);
    notifyListeners();
  }

  /// Beim Programmstart: Zeiterfassung beginnen, falls so eingestellt
  /// (siehe [shouldAutoTrack]). Gibt `true` zurück, wenn sie gestartet wurde.
  ///
  /// Wartet vorher bis zu [syncWait] auf den Sync: Läuft die Zeiterfassung
  /// schon auf einem anderen Gerät, wird sie nicht ein zweites Mal gestartet.
  /// (Ohne Netz startet sie danach trotzdem; der Sync löst das später auf.)
  Future<bool> autoStartTracking({
    Duration syncWait = const Duration(seconds: 10),
  }) async {
    final mode = await _repo.loadAutoTrack();
    if (mode == AutoTrack.off) return false;
    await sync.waitUntilSynced(syncWait);
    final until = await _repo.loadAutoTrackUntil();
    final started = await _repo.exclusive(() async {
      data = await _repo.load();
      now = DateTime.now();
      stoppedToday = await _repo.stoppedOn(now);
      if (!shouldAutoTrack(
        mode,
        data,
        now,
        stoppedToday: stoppedToday,
        untilMinutes: until,
      )) {
        return false;
      }
      Repository.toggle(data, now, stoppedToday: stoppedToday);
      await _repo.saveSessions(data.sessions);
      await _repo.clearStopped();
      stoppedToday = false;
      return true;
    });
    _changed();
    if (started) await _syncNotification();
    return started;
  }

  /// Läuft auf diesem Gerät noch eine Arbeitszeit von einem früheren Tag,
  /// solange der Sync nicht verbunden ist, wurde sie oft längst auf einem
  /// anderen Gerät beendet (z. B. Rechner heruntergefahren, dann auf dem
  /// Handy „Feierabend“). Dann blockiert sie beim Programmstart den
  /// automatischen Start und die Startfrage.
  ///
  /// Wartet in diesem Fall bis zu [timeout] auf den Sync. Gibt `true` zurück,
  /// wenn danach neu entschieden werden soll: Der Sync ist verbunden und der
  /// Nutzer hat inzwischen nicht selbst gestartet, pausiert oder beendet.
  Future<bool> waitForStaleRunningSync(Duration timeout) async {
    final running = data.running;
    if (running == null ||
        !dayOf(running.start).isBefore(dayOf(DateTime.now())) ||
        !sync.enabled ||
        sync.status == SyncStatus.online) {
      return false;
    }
    final actions = _userActions;
    await sync.waitUntilSynced(timeout);
    return sync.status == SyncStatus.online && actions == _userActions;
  }

  /// Alle Daten und Einstellungen als JSON-Text.
  String exportJson() => Repository.exportJson(data);

  DateTime? _backupCheckedDay;

  /// Legt die wöchentliche Sicherung an, falls sie fällig ist (siehe
  /// [AutoBackup.runIfDue]) – mit dem Stand beim Aufruf. Sieht höchstens
  /// einmal am Tag nach.
  Future<void> backupIfDue() async {
    final backups = this.backups;
    final now = DateTime.now();
    if (backups == null || _backupCheckedDay == dayOf(now)) return;
    _backupCheckedDay = dayOf(now);
    try {
      await backups.runIfDue(data, now);
    } catch (e) {
      debugPrint('Automatische Sicherung: $e');
      _backupCheckedDay = null; // bald erneut versuchen
    }
  }

  /// Ersetzt alles durch die Sicherung [backup] vom [at]. Der heutige Stand
  /// wird vorher gesichert; gelingt das nicht, bleibt alles, wie es ist.
  Future<void> restoreBackup(AppData backup, DateTime at) =>
      _changeFromBackup((current) {
        endRunningSessions(backup, current, at);
        return backup;
      });

  /// Ergänzt nur, was seit der Sicherung [backup] vom [at] verschwunden ist
  /// (siehe [MissingEntries]); alles andere bleibt. Sichert vorher wie
  /// [restoreBackup].
  Future<void> addMissingFromBackup(AppData backup, DateTime at) =>
      _changeFromBackup((current) {
        endRunningSessions(backup, current, at);
        MissingEntries.of(backup, current, DateTime.now()).addTo(current);
        return current;
      });

  Future<void> _changeFromBackup(AppData Function(AppData current) change) async {
    await _repo.exclusive(() async {
      final current = await _repo.load();
      await backups?.saveBeforeReplace(current, DateTime.now());
      final changed = change(current);
      await _repo.saveAll(changed);
      if (changed.running != null) await _repo.clearStopped();
      data = changed;
    });
    now = DateTime.now();
    stoppedToday = await _repo.stoppedOn(now);
    _changed();
    await _syncNotification();
  }

  /// Sichert den aktuellen Stand vor einem Import. Gibt `false` zurück, wenn
  /// das nicht gelang.
  Future<bool> backupBeforeImport() async {
    try {
      final current = await _repo.exclusive(_repo.load);
      await backups?.saveBeforeReplace(current, DateTime.now());
      return true;
    } catch (e) {
      debugPrint('Sicherung vor dem Import: $e');
      return false;
    }
  }

  /// Ersetzt alle Daten und Einstellungen durch [imported].
  Future<void> importData(AppData imported) async {
    await _repo.exclusive(() async {
      await _repo.saveAll(imported);
      if (imported.running != null) await _repo.clearStopped();
      data = imported;
    });
    now = DateTime.now();
    _changed();
    await _syncNotification();
  }

  /// Steht die Ersteinrichtung noch aus (allererster Start auf diesem
  /// Gerät)? Beim Start mit [Repository.setupPending] gesetzt.
  bool setupPending = false;

  /// Ersteinrichtung abgeschlossen oder übersprungen.
  Future<void> finishSetup() async {
    setupPending = false;
    await _repo.saveSetupDone();
  }

  /// Zählt die Zurücksetzungen – damit sich Teile der Einstellungen, die
  /// ihren Stand selbst laden, danach neu aufbauen.
  int resets = 0;

  /// Ließen sich beim letzten Zurücksetzen alle automatischen Sicherungen
  /// löschen?
  bool backupsCleared = true;

  /// App zurücksetzen: löscht auf diesem Gerät alle Arbeitszeiten,
  /// Abwesenheiten und Einstellungen. Ein eingerichteter Sync wird vorher
  /// beendet – sonst würde das Löschen an die anderen Geräte verteilt; mit
  /// [deleteRemote] werden dabei auch die Daten auf dem Server gelöscht.
  ///
  /// Danach steht die Ersteinrichtung wieder aus ([setupPending]).
  ///
  /// Gibt `false` zurück, wenn der Server nicht erreichbar war: Dann ist
  /// nichts gelöscht, auch nicht auf diesem Gerät.
  Future<bool> resetApp({bool deleteRemote = false}) async {
    if (sync.enabled && !await sync.disable(deleteRemote: deleteRemote)) {
      return false;
    }
    _userActions++;
    await _repo.exclusive(() async {
      await _repo.clear();
      data = await _repo.load();
    });
    setupPending = true;
    backupsCleared = true;
    try {
      await backups?.clear();
    } catch (e) {
      backupsCleared = false;
      debugPrint('Sicherungen löschen: $e');
    }
    _loadedJson = null;
    now = DateTime.now();
    stoppedToday = false;
    resets++;
    // Einstellungen dieses Geräts: zurück auf den Standard.
    await loadDeviceSettings();
    if (presence.isEmpty) await PresenceService.instance.apply(presence);
    await UpdateService.instance.reset();
    if (Autostart.instance.supported) {
      try {
        await Autostart.instance.setEnabled(false);
      } on Exception catch (e) {
        debugPrint('Autostart: $e');
      }
    }
    _changed();
    await _syncNotification();
    return true;
  }

  @override
  void dispose() {
    _ticker?.cancel();
    sync.removeListener(_updateBackgroundSync);
    _tabChanges?.cancel();
    _tabReload?.cancel();
    sync.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
