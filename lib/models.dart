import 'dart:convert';
import 'dart:math';

import 'holidays.dart';

export 'holidays.dart' show FederalState;

/// Normalisiert einen Zeitpunkt auf den Tagesbeginn (lokale Zeit).
DateTime dayOf(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

String dayKey(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

final _rnd = Random();

String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rnd.nextInt(0x7fffffff).toRadixString(36)}';

/// Längste Notiz, die man eingeben kann (passt sicher in einen
/// Sync-Datensatz, siehe SyncService.maxRecordBytes).
const maxNoteLength = 2000;

/// Ein Arbeitszeit-Block. [end] == null bedeutet: läuft gerade.
/// Kürzere Unterbrechungen gelten nicht als Pause.
const minBreak = Duration(minutes: 1);

class WorkSession {
  WorkSession({
    required this.id,
    required this.start,
    this.end,
    this.note,
    this.projectId,
  });

  final String id;
  DateTime start;
  DateTime? end;
  String? note;

  /// Projekt, auf das die Arbeitszeit gebucht ist ([Project.id]); `null` =
  /// Standardprojekt. Bleibt erhalten, auch wenn das Buchen auf Projekte
  /// ausgeschaltet ist (siehe [Settings.projectBooking]).
  String? projectId;

  bool get isRunning => end == null;

  Duration durationAt(DateTime now) {
    final e = end ?? now;
    final d = e.difference(start);
    return d.isNegative ? Duration.zero : d;
  }

  WorkSession copy() =>
      WorkSession(
          id: id, start: start, end: end, note: note, projectId: projectId);

  /// `start`/`end` sind Ortszeit ohne Zone (wie seit jeher, für ältere
  /// App-Versionen). `startUtc`/`endUtc` halten zusätzlich den exakten
  /// Zeitpunkt fest und gehen vor: Ortszeit allein ist in der doppelten
  /// Stunde der Zeitumstellung mehrdeutig und verschiebt sich, wenn die
  /// Zeitzone des Geräts wechselt. Ältere Versionen lassen die Felder beim
  /// Speichern weg – dann gilt wieder die Ortszeit.
  Map<String, dynamic> toJson() => {
        'id': id,
        'start': start.toLocal().toIso8601String(),
        'startUtc': start.toUtc().toIso8601String(),
        if (end != null) 'end': end!.toLocal().toIso8601String(),
        if (end != null) 'endUtc': end!.toUtc().toIso8601String(),
        if (note != null && note!.isNotEmpty) 'note': note,
        // Ältere Versionen kennen das Feld nicht und lassen es beim Speichern
        // weg – die Arbeitszeit zählt dann zum Standardprojekt.
        if (projectId != null) 'projectId': projectId,
      };

  factory WorkSession.fromJson(Map<String, dynamic> j) => WorkSession(
        id: j['id'] as String,
        start: _time(j['startUtc'], j['start'])!,
        end: _time(j['endUtc'], j['end']),
        note: j['note'] as String?,
        projectId: switch (j['projectId']) {
          final String p when p.isNotEmpty => p,
          _ => null,
        },
      );

  static DateTime? _time(Object? utc, Object? local) {
    if (utc is String) return DateTime.parse(utc).toLocal();
    if (local is String) return DateTime.parse(local).toLocal();
    if (local == null) return null;
    throw const FormatException('Ungültige Zeit');
  }
}

/// Längster Name eines Projekts.
const maxProjectNameLength = 60;

/// Größtes Stundenbudget eines Projekts (99.999 Stunden).
const maxProjectBudgetMinutes = 99999 * 60;

/// Name des Standardprojekts, solange keiner vergeben ist (siehe
/// [Settings.defaultProjectName]).
const fallbackProjectName = 'Allgemein';

/// Ein Projekt, auf das Arbeitszeiten gebucht werden können (siehe
/// [WorkSession.projectId]). Das Standardprojekt gibt es immer; es ist kein
/// Eintrag in [AppData.projects], nur sein Name ist eine Einstellung.
class Project {
  Project({required this.id, required this.name});

  final String id;
  String name;

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  factory Project.fromJson(Map<String, dynamic> j) {
    final id = j['id'], name = j['name'];
    if (id is! String || id.isEmpty || name is! String) {
      throw const FormatException('Ungültiges Projekt');
    }
    return Project(id: id, name: name);
  }
}

/// Eine Projektgruppe: fasst Projekte zusammen (z. B. je Kunde). In Auswahl
/// und Projektliste stehen sie unter dem Namen der Gruppe, mit
/// Projektfarben tragen sie Schattierungen derselben Farbe, und Berichte
/// lassen sich je Gruppe erstellen. Gespeichert in
/// [Settings.projectGroups].
class ProjectGroup {
  ProjectGroup({required this.id, required this.name, this.color,
      List<String>? projects, Map<String, int>? shades})
      : projects = projects ?? [],
        shades = shades ?? {};

  final String id;
  String name;

  /// Farbe der Gruppe (Platz in der Palette); `null` = aus der ID
  /// abgeleitet ([fallbackProjectColor]).
  int? color;

  /// Projekte der Gruppe ([Project.id]) in der Reihenfolge, in der sie
  /// hinzukamen (nicht ihre Reihenfolge in Listen). IDs gelöschter Projekte
  /// stören nicht.
  final List<String> projects;

  /// Schattierung je Projekt (0 bis [projectShadeCount] − 1), vergeben beim
  /// Aufnehmen in die Gruppe ([AppData.nextShade]) und danach fest – auch
  /// wenn andere Projekte die Gruppe verlassen. Siehe
  /// [AppData.projectShade].
  final Map<String, int> shades;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (color != null) 'color': color,
        'projects': projects,
        if (shades.isNotEmpty) 'shades': shades,
      };

  /// `null`, wenn [j] keine gültige Gruppe ist.
  static ProjectGroup? tryFromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], name = j['name'];
    if (id is! String || id.isEmpty || name is! String) return null;
    return ProjectGroup(
      id: id,
      name: name,
      color: switch (j['color']) {
        final int c when c >= 0 && c < projectColorCount => c,
        _ => null,
      },
      projects: {
        for (final p in (j['projects'] as List?) ?? const [])
          if (p case final String p when p.isNotEmpty) p,
      }.toList(),
      shades: {
        if (j['shades'] case final Map m)
          for (final e in m.entries)
            if ((e.key, e.value)
                case (final String k, final int v)
                when v >= 0 && v < projectShadeCount)
              k: v,
      },
    );
  }
}

/// Anzahl der Schattierungen je Projektfarbe (für Projekte einer Gruppe).
const projectShadeCount = 3;

/// Anzahl der Projektfarben (Plätze der Palette, siehe `projectPalette` in
/// project_colors.dart). Gespeichert wird je Projekt nur der Platz
/// ([Settings.projectColorMap]) – der Farbton dazu richtet sich nach hellem
/// oder dunklem Farbschema.
const projectColorCount = 6;

/// Platz in der Palette für ein Projekt, dem (noch) keiner zugewiesen ist –
/// aus der ID abgeleitet und damit auf allen Geräten gleich (nicht
/// `hashCode`: der unterscheidet sich zwischen Web und nativ).
int fallbackProjectColor(String id) {
  var h = 0;
  for (final c in id.codeUnits) {
    h = (h * 31 + c) & 0x3fffffff;
  }
  return h % projectColorCount;
}

/// Sortiert Projekte in die Reihenfolge [order] (Projekt-IDs, siehe
/// [Settings.projectOrder]). Projekte, die dort fehlen (z. B. auf einem
/// Gerät mit älterer App-Version angelegt), stehen dahinter – wie ohne
/// Reihenfolge nach Namen (ohne Groß-/Kleinschreibung), bei gleichem Namen
/// nach ID. So ist das Ergebnis auf allen Geräten gleich.
void sortProjects(List<Project> projects, [List<String> order = const []]) {
  final rank = <String, int>{};
  for (final id in order) {
    rank.putIfAbsent(id, () => rank.length);
  }
  projects.sort((a, b) {
    final ra = rank[a.id], rb = rank[b.id];
    if (ra != null || rb != null) {
      if (ra == null) return 1;
      if (rb == null) return -1;
      return ra.compareTo(rb);
    }
    final c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return c != 0 ? c : a.id.compareTo(b.id);
  });
}

enum AbsenceType {
  sick('Krank'),
  vacation('Urlaub'),
  other('Andere Abwesenheit'),

  /// Überstundenabbau (Gleitzeittag): frei, aber ohne Gutschrift – am Tag
  /// gilt das normale Soll, sodass die Soll-Stunden vom Stundenkonto
  /// abgezogen werden. Wird als eigene Datensatzart synchronisiert (siehe
  /// `sync_records.dart`), damit ältere App-Versionen sie nicht als
  /// „Andere Abwesenheit“ gutschreiben.
  overtime('Überstundenabbau'),

  /// Gesetzlicher Feiertag – wird automatisch aus dem Bundesland berechnet
  /// und nicht gespeichert.
  holiday('Feiertag'),

  /// Schulferien oder Schließzeit (Kita, Hort …): nur eine Markierung im
  /// Kalender, ohne Wirkung auf das Stundenkonto. Liegt deshalb nicht bei
  /// den Abwesenheiten, sondern in [AppData.closures] – und darf sich mit
  /// Abwesenheiten und anderen Schließzeiten überschneiden.
  closure('Ferien / Schließzeit');

  const AbsenceType(this.label);
  final String label;

  /// Abwesenheiten, die man selbst eintragen kann (wirken aufs Stundenkonto).
  static const editable = [sick, vacation, other, overtime];

  /// Alles, was sich im Dialog eintragen lässt.
  static const selectable = [...editable, closure];
}

/// Abwesenheit über einen oder mehrere Tage (inklusive [from] und [to]).
class Absence {
  Absence({
    required this.id,
    required this.type,
    required DateTime from,
    required DateTime to,
    this.note,
    this.half = false,
  })  : from = dayOf(from),
        to = dayOf(to);

  final String id;
  AbsenceType type;
  DateTime from;
  DateTime to;
  String? note;

  /// Halber Feiertag (Heiligabend/Silvester) – nur bei Feiertagen, die
  /// automatisch berechnet und nicht gespeichert werden.
  final bool half;

  bool get isHoliday => type == AbsenceType.holiday;

  /// Schulferien/Schließzeit – ohne Wirkung auf das Stundenkonto.
  bool get isClosure => type == AbsenceType.closure;

  /// Überstundenabbau – frei, aber ohne Gutschrift (siehe
  /// [AbsenceType.overtime]).
  bool get isOvertime => type == AbsenceType.overtime;

  /// Trägt die Notiz den Namen (Feiertag, „Sommerferien“ …)?
  bool get isNamed => isHoliday || isClosure;

  /// Anzeigename: bei Feiertagen der Name des Feiertags, bei
  /// Ferien/Schließzeiten der eingetragene Name.
  String get label => isNamed ? (note ?? type.label) : type.label;

  bool covers(DateTime day) {
    final d = dayOf(day);
    return !d.isBefore(from) && !d.isAfter(to);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'from': dayKey(from),
        'to': dayKey(to),
        if (note != null && note!.isNotEmpty) 'note': note,
      };

  factory Absence.fromJson(Map<String, dynamic> j) => Absence(
        id: j['id'] as String,
        type: AbsenceType.values.firstWhere((t) => t.name == j['type'],
            orElse: () => AbsenceType.other),
        from: DateTime.parse(j['from'] as String),
        to: DateTime.parse(j['to'] as String),
        note: j['note'] as String?,
      );
}

/// Wie viel von Heiligabend bzw. Silvester frei ist.
enum DayOff {
  /// Normaler Arbeitstag.
  none('Kein'),

  /// Halber Feiertag: halbes Soll, Urlaub zählt als halber Tag.
  half('Halb'),

  /// Ganzer Feiertag: kein Soll, kein Urlaub nötig.
  full('Ganz');

  const DayOff(this.label);

  final String label;

  static DayOff? byName(Object? name) =>
      values.where((v) => v.name == name).firstOrNull;
}

class Settings {
  Settings({
    this.startBalanceMinutes = 0,
    this.weeklyHours = 40,
    this.dailyHours = 8,
    Set<int>? workdays,
    this.manualDailyHours = false,
    Map<int, int>? dailyMinutes,
    DateTime? startDate,
    this.showNotification = true,
    this.notificationFrom = 6 * 60,
    this.notificationUntil = 20 * 60,
    this.federalState,
    this.schoolHolidayState,
    this.absenceWorkFactor = 1,
    this.lateWorkMinutes,
    this.lateWorkFactor = 1,
    this.stackWorkFactors = false,
    this.reminderMinutes,
    this.targetReminder = true,
    this.weekTargetReminder = false,
    this.forgottenReminder = true,
    this.forgottenReminderMinutes = 10 * 60,
    this.christmasEve = DayOff.half,
    this.newYearsEve = DayOff.half,
    this.autoBreak = false,
    this.autoBreakMinutes = 12 * 60,
    this.autoBreakLength = 30,
    this.breakReminder = false,
    this.breakReminderFrom = 12 * 60,
    this.breakReminderUntil = 13 * 60,
    this.breakReminderLength = 30,
    this.labourLaw = false,
    this.labourLawMaxDay = true,
    this.labourLawRest = true,
    this.labourLawBreaks = true,
    this.labourLawDeductBreaks = false,
    this.projectBooking = false,
    this.defaultProjectName,
    this.resumeLastProject = true,
    Map<int, String>? weekdayProjects,
    List<String>? projectOrder,
    this.projectColors = false,
    Map<String, int>? projectColorMap,
    List<String>? archivedProjects,
    this.projectGrouping = false,
    List<ProjectGroup>? projectGroups,
    this.projectBudgeting = false,
    Map<String, int>? projectBudgets,
    List<SettingsPeriod>? periods,
    Map<int, double>? vacationEntitlement,
    Map<int, double>? vacationCarryOver,
    this.vacationExpiry = defaultVacationExpiry,
  })  : periods = periods ?? [],
        vacationEntitlement = vacationEntitlement ?? {},
        vacationCarryOver = vacationCarryOver ?? {},
        weekdayProjects = weekdayProjects ?? {},
        projectOrder = projectOrder ?? [],
        projectColorMap = projectColorMap ?? {},
        archivedProjects = archivedProjects ?? [],
        projectGroups = projectGroups ?? [],
        projectBudgets = projectBudgets ?? {},
        workdays = workdays ?? {1, 2, 3, 4, 5},
        dailyMinutes = dailyMinutes ?? {},
        startDate = dayOf(startDate ?? DateTime.now());

  /// Startwert des Stundenkontos in Minuten (kann negativ sein).
  int startBalanceMinutes;

  double weeklyHours;

  /// Soll-Stunden pro Arbeitstag.
  double dailyHours;

  /// Arbeitstage als [DateTime.weekday] (1 = Montag … 7 = Sonntag).
  Set<int> workdays;

  /// Tagesstunden je Wochentag einzeln festlegen ([dailyMinutes]) statt
  /// für alle Arbeitstage gleich ([dailyHours]).
  bool manualDailyHours;

  /// Soll-Minuten je Wochentag ([DateTime.weekday]) bei [manualDailyHours].
  /// Fehlt ein Arbeitstag, gelten die [dailyHours].
  Map<int, int> dailyMinutes;

  /// Ab diesem Tag wird das Stundenkonto berechnet.
  DateTime startDate;

  /// Start/Pause-Steuerung im Benachrichtigungsbereich anzeigen.
  bool showNotification;

  /// Zeitraum (Minuten nach Mitternacht), in dem die Steuer-Benachrichtigung
  /// an Arbeitstagen auch ohne laufende Arbeitszeit angezeigt wird (siehe
  /// `trackingNotificationVisible`). Läuft die Arbeitszeit, wird sie immer
  /// angezeigt.
  int notificationFrom;
  int notificationUntil;

  /// Bundesland für die automatischen Feiertage (`null` = keine Feiertage).
  FederalState? federalState;

  /// Bundesland, dessen Schulferien im Kalender erscheinen (`null` = keine).
  /// Unabhängig von [federalState] – und kein Feld der Zeiträume, weil
  /// Schulferien das Stundenkonto nicht berühren.
  FederalState? schoolHolidayState;

  /// Faktor für Arbeit an Feiertagen, im Urlaub und bei anderer
  /// Abwesenheit (z. B. 1,5 oder 2). 1 = jede Stunde zählt einfach.
  double absenceWorkFactor;

  /// Uhrzeit (Minuten nach Mitternacht), ab der Arbeit mit
  /// [lateWorkFactor] zählt (`null` = kein Spätarbeits-Faktor).
  int? lateWorkMinutes;

  /// Faktor für Arbeit nach [lateWorkMinutes] (z. B. 1,25 oder 1,5).
  /// Gilt nur für die Arbeitszeit selbst, nicht für Pausen.
  double lateWorkFactor;

  /// Treffen Abwesenheits- und Abend-Faktor zusammen (z. B. abends an einem
  /// Feiertag): `true` = die Zuschläge addieren sich, `false` = es gilt nur
  /// der höhere Faktor.
  bool stackWorkFactors;

  /// Uhrzeit (Minuten nach Mitternacht), zu der an Arbeitstagen an den
  /// Start der Zeiterfassung erinnert wird, falls noch nicht gestartet
  /// (`null` = keine Erinnerung).
  int? reminderMinutes;

  /// Benachrichtigen, sobald an einem Arbeitstag die Tagesstunden erreicht
  /// sind (nicht an Feiertagen und bei Abwesenheit).
  bool targetReminder;

  /// Benachrichtigen, sobald in der Woche (Montag bis Sonntag) die
  /// Wochenstunden erreicht sind – das Soll der Woche ohne Feiertage und
  /// Abwesenheiten (siehe `weekTargetReachedAt`).
  bool weekTargetReminder;

  /// Nachfragen, wenn die Arbeitszeit ungewöhnlich lange läuft und das
  /// Ausstempeln womöglich vergessen wurde (siehe `forgottenStop`). Gilt nur
  /// für dieses Gerät, wie die Erinnerungen.
  bool forgottenReminder;

  /// Nach so vielen Minuten Arbeitszeit am Stück wird gefragt.
  int forgottenReminderMinutes;

  /// Heiligabend (24.12.): normaler Arbeitstag, halber Feiertag (halbes
  /// Soll) oder ganz frei (wie ein Feiertag).
  DayOff christmasEve;

  /// Silvester (31.12.), wie [christmasEve].
  DayOff newYearsEve;

  /// Die beiden Tage als Schalter früherer Versionen (`halfHolidays`):
  /// `true` = beide halb, `false` = beide ganz frei, `null` = mit dem alten
  /// Schalter nicht darstellbar (unterschiedlich oder normaler Arbeitstag).
  bool? get legacyHalfHolidays => christmasEve != newYearsEve
      ? null
      : switch (christmasEve) {
          DayOff.half => true,
          DayOff.full => false,
          DayOff.none => null,
        };

  /// Einstellung für Heiligabend bzw. Silvester ([day] ist der 24. oder
  /// 31.12.; sonst `null`).
  DayOff? dayOffOn(DateTime day) => day.month != 12
      ? null
      : switch (day.day) { 24 => christmasEve, 31 => newYearsEve, _ => null };

  /// Pause automatisch beginnen: Läuft um [autoBreakMinutes] die
  /// Arbeitszeit, wird sie unterbrochen und nach [autoBreakLength] Minuten
  /// fortgesetzt (siehe `applyAutoBreak`). Gilt nur für dieses Gerät, wie
  /// die Erinnerungen.
  bool autoBreak;

  /// Beginn der automatischen Pause (Minuten nach Mitternacht).
  int autoBreakMinutes;

  /// Länge der automatischen Pause in Minuten.
  int autoBreakLength;

  /// An das Ende der Pause erinnern: Beginnt eine Pause zwischen
  /// [breakReminderFrom] und [breakReminderUntil], wird nach
  /// [breakReminderLength] Minuten benachrichtigt – mit Knopf zum
  /// Weiterarbeiten (siehe `breakReminderAt`). Gilt nur für dieses Gerät.
  bool breakReminder;

  /// Frühester Beginn der Pause für die Erinnerung (Minuten nach Mitternacht).
  int breakReminderFrom;

  /// Spätester Beginn der Pause für die Erinnerung (Minuten nach
  /// Mitternacht, einschließlich).
  int breakReminderUntil;

  /// Nach so vielen Minuten Pause wird erinnert.
  int breakReminderLength;

  /// Hinweise nach dem Arbeitszeitgesetz (siehe `labourLawHints`). Nur wenn
  /// eingeschaltet, gelten die einzelnen Prüfungen und der Pausenabzug.
  bool labourLaw;

  /// Hinweis bei mehr als 10 Stunden Arbeitszeit am Tag (§ 3 ArbZG).
  bool labourLawMaxDay;

  /// Hinweis bei weniger als 11 Stunden Ruhezeit seit dem letzten
  /// Feierabend (§ 5 ArbZG).
  bool labourLawRest;

  /// Hinweis bei zu kurzer Pause (§ 4 ArbZG: 30 Minuten bei mehr als 6,
  /// 45 Minuten bei mehr als 9 Stunden).
  bool labourLawBreaks;

  /// Fehlende Pause nach § 4 ArbZG von der Arbeitszeit abziehen (siehe
  /// `legalBreakDeduction`). Bestimmt das Stundenkonto, gilt also wie die
  /// anderen [periodFields] nicht rückwirkend.
  bool labourLawDeductBreaks;

  bool get checksMaxDay => labourLaw && labourLawMaxDay;
  bool get checksRest => labourLaw && labourLawRest;
  bool get checksBreaks => labourLaw && labourLawBreaks;

  /// Wird fehlende Pause tatsächlich abgezogen?
  bool get deductsLegalBreaks => labourLaw && labourLawDeductBreaks;

  /// Auf Projekte buchen: Beim Start lässt sich ein Projekt wählen (siehe
  /// [AppData.projects]); ohne Auswahl zählt die Arbeitszeit zum
  /// Standardprojekt. Ausgeschaltet bleiben Projekte und Buchungen
  /// gespeichert, werden aber nirgends angezeigt.
  bool projectBooking;

  /// Name des Standardprojekts (`null` = [fallbackProjectName]).
  String? defaultProjectName;

  /// Nach einer Pause im letzten Projekt weiterarbeiten (siehe
  /// [AppData.autoProjectId]); ausgeschaltet beginnt jeder Start ohne
  /// Auswahl im Standardprojekt.
  bool resumeLastProject;

  /// Standardprojekt je Wochentag ([DateTime.weekday] → [Project.id]): An
  /// diesen Tagen beginnt ein Start ohne Auswahl in diesem Projekt statt im
  /// Standardprojekt (siehe [AppData.dayProjectId]). Fehlt ein Tag, gilt das
  /// Standardprojekt.
  Map<int, String> weekdayProjects;

  /// Reihenfolge der Projekte ([Project.id]), von Hand sortiert (siehe
  /// [sortProjects]). Leer = nach Namen. Als eine Einstellung statt als Feld
  /// je Projekt: Ältere App-Versionen übergehen sie, statt sie beim
  /// Umbenennen eines Projekts zu verlieren, und sortieren zwei Geräte
  /// gleichzeitig um, gewinnt eine Reihenfolge ganz – auf allen Geräten
  /// dieselbe. IDs gelöschter Projekte stören nicht.
  List<String> projectOrder;

  /// Projektfarben: Jedes Projekt bekommt automatisch eine Farbe (änderbar),
  /// an der es in Auswahl, Listen und Zeitstrahl wiederzuerkennen ist (siehe
  /// [AppData.showProjectColors]). Ausgeschaltet bleiben die Zuweisungen
  /// gespeichert.
  bool projectColors;

  /// Farbe je Projekt ([Project.id] → Platz in der Palette, 0 bis
  /// [projectColorCount] − 1). Wie [projectOrder] eine Einstellung statt
  /// eines Felds je Projekt, damit ältere App-Versionen sie beim Umbenennen
  /// nicht verlieren. Einträge gelöschter Projekte stören nicht.
  Map<String, int> projectColorMap;

  /// Archivierte Projekte ([Project.id]): abgeschlossen, stehen nirgends
  /// mehr zur Wahl (siehe [AppData.selectableProjects]), bleiben aber an
  /// ihren Arbeitszeiten, im Export und im Bericht. Wie [projectOrder] eine
  /// Einstellung statt eines Felds je Projekt, damit ältere App-Versionen
  /// sie beim Umbenennen nicht verlieren. IDs gelöschter Projekte stören
  /// nicht.
  List<String> archivedProjects;

  /// Projektgruppen verwenden: Projekte lassen sich in Gruppen
  /// zusammenfassen ([projectGroups]). Ausgeschaltet bleiben die Gruppen
  /// gespeichert, wirken aber nirgends (siehe [AppData.groups]).
  bool projectGrouping;

  /// Projektgruppen in ihrer Reihenfolge (siehe [ProjectGroup]). Wie [projectOrder] eine Einstellung statt eines
  /// Felds je Projekt, damit ältere App-Versionen sie beim Umbenennen nicht
  /// verlieren.
  List<ProjectGroup> projectGroups;

  /// Stundenbudgets verwenden ([projectBudgets]). Ausgeschaltet bleiben sie
  /// gespeichert, wirken aber nirgends (siehe [AppData.budgetOf]).
  bool projectBudgeting;

  /// Stundenbudget je Projekt ([Project.id] → Minuten, siehe
  /// [AppData.budgetOf]). Wie [projectOrder] eine Einstellung statt eines
  /// Felds je Projekt, damit ältere App-Versionen es beim Umbenennen nicht
  /// verlieren. IDs gelöschter Projekte stören nicht.
  Map<String, int> projectBudgets;

  /// Frühere Werte der Berechnungs-Einstellungen ([periodFields]), nach
  /// [SettingsPeriod.until] aufsteigend sortiert: Für Tage bis dahin gelten
  /// sie statt der aktuellen. So ändert eine neue Einstellung (z. B. weniger
  /// Arbeitstage) nicht rückwirkend das Stundenkonto.
  List<SettingsPeriod> periods;

  /// Urlaubsanspruch je Jahr ab dem jeweiligen Jahr (Jahr → Tage, halbe Tage
  /// möglich): gilt bis zum nächsten späteren Eintrag; vor dem ersten
  /// Eintrag gilt der erste. Leer = [defaultVacationDays] in jedem Jahr.
  Map<int, double> vacationEntitlement;

  /// Von Hand festgelegter Übertrag aus dem Vorjahr (Jahr → Tage) – sonst
  /// der Rest des Vorjahrs (siehe `vacationAccount`).
  Map<int, double> vacationCarryOver;

  /// Bis zu diesem Tag (`MM-DD`) im Folgejahr ist ein Übertrag zu nehmen,
  /// sonst verfällt er; leer = verfällt nicht.
  String vacationExpiry;

  static const defaultVacationDays = 30.0;
  static const defaultVacationExpiry = '03-31';

  /// Urlaubsanspruch im Jahr [year].
  double vacationDaysIn(int year) {
    final years = vacationEntitlement.keys.toList()..sort();
    if (years.isEmpty) return defaultVacationDays;
    final from = years.lastWhere((y) => y <= year, orElse: () => years.first);
    return vacationEntitlement[from]!;
  }

  /// Seit welchem Jahr der Anspruch von [year] gilt (`null` = Standard bzw.
  /// seit Beginn).
  int? vacationEntitlementSince(int year) {
    final years = vacationEntitlement.keys.toList()..sort();
    final from = years.where((y) => y <= year).lastOrNull;
    return from == null || from == years.first ? null : from;
  }

  /// Setzt den Urlaubsanspruch ab [year] bis zum nächsten späteren Eintrag.
  void setVacationDaysFrom(int year, double days) {
    final m = {...vacationEntitlement};
    // Noch nichts eingetragen: Bis dahin galt der Standard.
    if (m.isEmpty && year > startDate.year) {
      m[startDate.year] = defaultVacationDays;
    }
    final years = m.keys.toList()..sort();
    // Gilt das Jahr bisher über den ersten Eintrag, wird es selbst der
    // erste – frühere Jahre behalten so ihren Anspruch nur, wenn sie
    // eigene Einträge haben.
    if (years.isNotEmpty && year < years.first) {
      m[years.first] = vacationDaysIn(years.first);
    }
    m[year] = days;
    // Gleich wie der vorige Eintrag: überflüssig.
    final sorted = m.keys.toList()..sort();
    for (var i = sorted.length - 1; i > 0; i--) {
      if (m[sorted[i]] == m[sorted[i - 1]]) m.remove(sorted[i]);
    }
    if (m.length == 1 && m.values.single == defaultVacationDays) m.clear();
    vacationEntitlement = m;
  }

  /// Tag im Jahr [year], bis zu dem der Übertrag aus dem Vorjahr zu nehmen
  /// ist; `null` = verfällt nicht.
  DateTime? vacationExpiryIn(int year) {
    final p = vacationExpiry.split('-');
    if (p.length != 2) return null;
    final m = int.tryParse(p[0]), d = int.tryParse(p[1]);
    if (m == null || d == null || m < 1 || m > 12 || d < 1 || d > 31) {
      return null;
    }
    // 29.02. in Jahren ohne Schalttag: der letzte Februar.
    return DateTime(year, m, min(d, DateTime(year, m + 1, 0).day));
  }

  /// Einstellungen, die das Stundenkonto eines Tages bestimmen.
  static const periodFields = [
    'weeklyHours',
    'dailyHours',
    'workdays',
    'manualDailyHours',
    'dailyMinutes',
    'federalState',
    'absenceWorkFactor',
    'lateWorkMinutes',
    'lateWorkFactor',
    'stackWorkFactors',
    'christmasEve',
    'newYearsEve',
    'labourLaw',
    'labourLawDeductBreaks',
  ];

  /// Die aktuellen Werte von [periodFields] (fehlende als `null`).
  Map<String, dynamic> periodValues() {
    final j = toJson();
    return {for (final f in periodFields) f: j[f]};
  }

  /// Index des Zeitraums in [periods], der für [day] gilt; `-1` = aktuelle
  /// Einstellungen.
  int periodIndexFor(DateTime day) {
    final d = dayOf(day);
    for (var i = 0; i < periods.length; i++) {
      if (!d.isAfter(periods[i].until)) return i;
    }
    return -1;
  }

  /// Einstellungen, wie sie am Tag des Zeitraums [index] galten.
  Settings forPeriod(int index) {
    if (index < 0) return this;
    // Zeiträume von vor dem manuellen Modus bzw. dem Pausenabzug kennen sie
    // nicht: dort aus.
    return Settings.fromJson({
      ...toJson(),
      'manualDailyHours': false,
      'labourLaw': false,
      'labourLawDeductBreaks': false,
      ...periods[index].values,
    })
      ..periods = const [];
  }

  /// Felder des Arbeitszeitmodells (Teil von [periodFields]): Wochen- und
  /// Tagesstunden sowie Arbeitstage.
  static const workTimeFields = [
    'weeklyHours',
    'dailyHours',
    'workdays',
    'manualDailyHours',
    'dailyMinutes',
  ];

  /// Die aktuellen Werte von [workTimeFields].
  Map<String, dynamic> workTimeValues() {
    final j = toJson();
    return {for (final f in workTimeFields) f: j[f]};
  }

  /// Übernimmt Werte von [periodFields] (z. B. aus [periodValues]) in die
  /// aktuellen Einstellungen.
  void setPeriodValues(Map<String, dynamic> values) {
    final x = Settings.fromJson({...toJson(), ...values});
    weeklyHours = x.weeklyHours;
    dailyHours = x.dailyHours;
    workdays = x.workdays;
    manualDailyHours = x.manualDailyHours;
    dailyMinutes = x.dailyMinutes;
    federalState = x.federalState;
    absenceWorkFactor = x.absenceWorkFactor;
    lateWorkMinutes = x.lateWorkMinutes;
    lateWorkFactor = x.lateWorkFactor;
    stackWorkFactors = x.stackWorkFactors;
    christmasEve = x.christmasEve;
    newYearsEve = x.newYearsEve;
    labourLaw = x.labourLaw;
    labourLawDeductBreaks = x.labourLawDeductBreaks;
  }

  /// [periods] und die aktuellen Einstellungen als lückenlose Abschnitte,
  /// zeitlich aufsteigend; der letzte sind die aktuellen Einstellungen.
  List<SettingsSegment> segments() => [
        for (var i = 0; i < periods.length; i++)
          SettingsSegment(
            i == 0 ? null : _nextDay(periods[i - 1].until),
            periods[i].until,
            forPeriod(i).periodValues(),
          ),
        SettingsSegment(
            periods.isEmpty ? null : _nextDay(periods.last.until),
            null,
            periodValues()),
      ];

  /// Schreibt [segs] (lückenlos, aufsteigend) zurück; aufeinanderfolgende
  /// Abschnitte mit gleichen Werten werden zusammengefasst.
  void _setSegments(List<SettingsSegment> segs) {
    final merged = <SettingsSegment>[];
    for (final seg in segs) {
      if (merged.isNotEmpty &&
          jsonEncode(merged.last.values) == jsonEncode(seg.values)) {
        merged.last.until = seg.until;
      } else {
        merged.add(seg);
      }
    }
    periods = [
      for (final seg in merged.take(merged.length - 1))
        SettingsPeriod(seg.until!, seg.values),
    ];
    setPeriodValues(merged.last.values);
  }

  /// Setzt die Werte [changes] (Teil von [periodFields]) für alle Tage von
  /// [from] bis [until] (`null` = ohne Grenze); andere Felder und Tage
  /// bleiben, wie sie sind. Ein [from] bis zum Erfassungsbeginn gilt seit
  /// Beginn.
  void applyPeriodValues(Map<String, dynamic> changes,
      {DateTime? from, DateTime? until}) {
    if (from != null && !dayOf(from).isAfter(startDate)) from = null;
    final segs = segments();
    void splitBefore(DateTime day) {
      for (var i = 0; i < segs.length; i++) {
        final seg = segs[i];
        if ((seg.from == null || seg.from!.isBefore(day)) &&
            (seg.until == null || !seg.until!.isBefore(day))) {
          segs.insert(
              i + 1, SettingsSegment(day, seg.until, {...seg.values}));
          seg.until = _prevDay(day);
          return;
        }
      }
    }

    if (from != null) splitBefore(dayOf(from));
    if (until != null) splitBefore(_nextDay(until));
    for (final seg in segs) {
      final afterFrom = from == null ||
          (seg.from != null && !seg.from!.isBefore(dayOf(from)));
      final beforeUntil = until == null ||
          (seg.until != null && !seg.until!.isAfter(dayOf(until)));
      if (afterFrom && beforeUntil) seg.values = {...seg.values, ...changes};
    }
    _setSegments(segs);
  }

  /// Erster Tag, ab dem bis [day] durchgehend die Werte [values] (Teil von
  /// [periodFields]) gelten; `null` = seit Erfassungsbeginn.
  DateTime? sameValuesSince(DateTime day, Map<String, dynamic> values) {
    final segs = segments();
    final d = dayOf(day);
    var i = segs.indexWhere((s) =>
        (s.from == null || !s.from!.isAfter(d)) &&
        (s.until == null || !s.until!.isBefore(d)));
    if (i < 0) return d;
    bool same(SettingsSegment s) => values.entries.every(
        (e) => jsonEncode(s.values[e.key]) == jsonEncode(e.value));
    while (i > 0 && same(segs[i - 1])) {
      i--;
    }
    return segs[i].from;
  }

  /// Arbeitszeitmodelle: Abschnitte mit gleichem Arbeitszeitmodell
  /// ([workTimeFields]) zusammengefasst, zeitlich aufsteigend. Das erste gilt
  /// seit Erfassungsbeginn ([WorkTimeModel.from] = `null`); Zeiträume vor
  /// dem Erfassungsbeginn (z. B. nachdem er verschoben wurde) fehlen.
  List<WorkTimeModel> workTimeModels() {
    final out = <WorkTimeModel>[];
    String? lastKey;
    for (final seg in segments()) {
      if (seg.until != null && seg.until!.isBefore(startDate)) continue;
      final from =
          seg.from == null || !seg.from!.isAfter(startDate) ? null : seg.from;
      final model = Settings.fromJson({...toJson(), ...seg.values})
        ..periods = const [];
      final key = model._workTimeKey;
      if (key == lastKey) {
        out.last = WorkTimeModel(out.last.from, seg.until, out.last.settings);
      } else {
        out.add(WorkTimeModel(from, seg.until, model));
      }
      lastKey = key;
    }
    return out;
  }

  /// Vergleichswert des Arbeitszeitmodells: das Soll je Arbeitstag und ob
  /// es je Tag festgelegt ist (dann auch die Wochenstunden, mit denen die
  /// Summe verglichen wird). Ohne Tagesstunden je Tag zählen die
  /// Wochenstunden nicht – sie sind dann nur abgeleitet.
  String get _workTimeKey => jsonEncode({
        for (final wd in workdays.toList()..sort()) '$wd': targetMinutesOn(wd),
        'manual': manualDailyHours,
        if (manualDailyHours) 'weekly': weeklyHours,
      });

  /// Arbeitszeitmodell [values] ([workTimeFields]) ab [from] (`null` = seit
  /// Erfassungsbeginn) – bis zum nächsten späteren Modell. Beginnt dort schon
  /// ein Modell, wird es ersetzt.
  void putWorkTimeModel(DateTime? from, Map<String, dynamic> values) {
    if (from != null && !dayOf(from).isAfter(startDate)) from = null;
    final next = workTimeModels()
        .where((m) =>
            m.from != null && (from == null || m.from!.isAfter(dayOf(from))))
        .firstOrNull;
    applyPeriodValues(values,
        from: from, until: next == null ? null : _prevDay(next.from!));
  }

  /// Entfernt das Arbeitszeitmodell, das am [from] beginnt: In seinem
  /// Zeitraum gilt dann das vorige Modell weiter. Das erste Modell bleibt.
  void removeWorkTimeModel(DateTime from) {
    final models = workTimeModels();
    final i = models.indexWhere((m) => m.from == dayOf(from));
    if (i <= 0) return;
    applyPeriodValues(models[i - 1].settings.workTimeValues(),
        from: models[i].from, until: models[i].until);
  }

  static DateTime _nextDay(DateTime d) => DateTime(d.year, d.month, d.day + 1);
  static DateTime _prevDay(DateTime d) => DateTime(d.year, d.month, d.day - 1);

  int get dailyTargetMinutes => (dailyHours * 60).round();

  /// Soll-Minuten an einem Arbeitstag mit dem Wochentag [weekday] – im
  /// manuellen Modus der einzeln festgelegte Wert.
  int targetMinutesOn(int weekday) =>
      (manualDailyHours ? dailyMinutes[weekday] : null) ?? dailyTargetMinutes;

  /// Summe der Soll-Minuten aller Arbeitstage einer Woche.
  int get weeklyTargetMinutes =>
      workdays.fold(0, (sum, wd) => sum + targetMinutesOn(wd));

  /// Im manuellen Modus: Passt die Summe der Tageszeiten nicht zu den
  /// [weeklyHours]? (Abweichung ab einer Minute.)
  bool get dailyMinutesMismatch =>
      manualDailyHours &&
      (weeklyTargetMinutes - (weeklyHours * 60).round()).abs() >= 1;

  Map<String, dynamic> toJson() => {
        'startBalanceMinutes': startBalanceMinutes,
        'weeklyHours': weeklyHours,
        'dailyHours': dailyHours,
        'workdays': workdays.toList()..sort(),
        'manualDailyHours': manualDailyHours,
        'dailyMinutes': {
          for (final wd in dailyMinutes.keys.toList()..sort())
            '$wd': dailyMinutes[wd],
        },
        'startDate': dayKey(startDate),
        'showNotification': showNotification,
        'notificationFrom': notificationFrom,
        'notificationUntil': notificationUntil,
        if (federalState != null) 'federalState': federalState!.name,
        if (schoolHolidayState != null)
          'schoolHolidayState': schoolHolidayState!.name,
        'absenceWorkFactor': absenceWorkFactor,
        if (lateWorkMinutes != null) 'lateWorkMinutes': lateWorkMinutes,
        'lateWorkFactor': lateWorkFactor,
        'stackWorkFactors': stackWorkFactors,
        if (reminderMinutes != null) 'reminderMinutes': reminderMinutes,
        'targetReminder': targetReminder,
        'weekTargetReminder': weekTargetReminder,
        'forgottenReminder': forgottenReminder,
        'forgottenReminderMinutes': forgottenReminderMinutes,
        'christmasEve': christmasEve.name,
        'newYearsEve': newYearsEve.name,
        'autoBreak': autoBreak,
        'autoBreakMinutes': autoBreakMinutes,
        'autoBreakLength': autoBreakLength,
        'breakReminder': breakReminder,
        'breakReminderFrom': breakReminderFrom,
        'breakReminderUntil': breakReminderUntil,
        'breakReminderLength': breakReminderLength,
        'labourLaw': labourLaw,
        'labourLawMaxDay': labourLawMaxDay,
        'labourLawRest': labourLawRest,
        'labourLawBreaks': labourLawBreaks,
        'labourLawDeductBreaks': labourLawDeductBreaks,
        'projectBooking': projectBooking,
        if (defaultProjectName != null) 'defaultProjectName': defaultProjectName,
        'resumeLastProject': resumeLastProject,
        if (weekdayProjects.isNotEmpty)
          'weekdayProjects': {
            for (final wd in weekdayProjects.keys.toList()..sort())
              '$wd': weekdayProjects[wd],
          },
        if (projectOrder.isNotEmpty) 'projectOrder': projectOrder,
        'projectColors': projectColors,
        if (projectColorMap.isNotEmpty)
          'projectColorMap': {
            for (final id in projectColorMap.keys.toList()..sort())
              id: projectColorMap[id],
          },
        if (archivedProjects.isNotEmpty)
          'archivedProjects': archivedProjects.toSet().toList()..sort(),
        'projectGrouping': projectGrouping,
        if (projectGroups.isNotEmpty)
          'projectGroups': [for (final g in projectGroups) g.toJson()],
        'projectBudgeting': projectBudgeting,
        if (projectBudgets.isNotEmpty)
          'projectBudgets': {
            for (final id in projectBudgets.keys.toList()..sort())
              id: projectBudgets[id],
          },
        if (periods.isNotEmpty)
          'periods': [for (final p in periods) p.toJson()],
        if (vacationEntitlement.isNotEmpty)
          'vacationEntitlement': _yearMap(vacationEntitlement),
        if (vacationCarryOver.isNotEmpty)
          'vacationCarryOver': _yearMap(vacationCarryOver),
        'vacationExpiry': vacationExpiry,
      };

  static Map<String, double> _yearMap(Map<int, double> m) => {
        for (final y in m.keys.toList()..sort()) '$y': m[y]!,
      };

  static Map<int, double> _readYearMap(Object? j) => {
        for (final e in ((j as Map?) ?? const {}).entries)
          if (int.tryParse('${e.key}') case final y?)
            if (e.value case final num v when v.isFinite)
              y: (v * 2).round() / 2,
      };

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
        startBalanceMinutes: (j['startBalanceMinutes'] as num?)?.toInt() ?? 0,
        weeklyHours: (j['weeklyHours'] as num?)?.toDouble() ?? 40,
        dailyHours: (j['dailyHours'] as num?)?.toDouble() ?? 8,
        workdays: (j['workdays'] as List?)
            ?.map((e) => (e as num).toInt())
            .toSet(),
        manualDailyHours: j['manualDailyHours'] as bool? ?? false,
        dailyMinutes: {
          for (final e in ((j['dailyMinutes'] as Map?) ?? const {}).entries)
            if (int.tryParse('${e.key}') case final wd?)
              if (e.value is num) wd: (e.value as num).round(),
        },
        startDate: j['startDate'] == null
            ? null
            : DateTime.parse(j['startDate'] as String),
        showNotification: j['showNotification'] as bool? ?? true,
        notificationFrom: (j['notificationFrom'] as num?)?.toInt() ?? 6 * 60,
        notificationUntil:
            (j['notificationUntil'] as num?)?.toInt() ?? 20 * 60,
        federalState: FederalState.byName(j['federalState'] as String?),
        schoolHolidayState:
            FederalState.byName(j['schoolHolidayState'] as String?),
        absenceWorkFactor:
            (j['absenceWorkFactor'] as num?)?.toDouble() ?? 1,
        lateWorkMinutes: (j['lateWorkMinutes'] as num?)?.toInt(),
        lateWorkFactor: (j['lateWorkFactor'] as num?)?.toDouble() ?? 1,
        stackWorkFactors: j['stackWorkFactors'] as bool? ?? false,
        reminderMinutes: (j['reminderMinutes'] as num?)?.toInt(),
        targetReminder: j['targetReminder'] as bool? ?? true,
        weekTargetReminder: j['weekTargetReminder'] as bool? ?? false,
        forgottenReminder: j['forgottenReminder'] as bool? ?? true,
        forgottenReminderMinutes:
            (j['forgottenReminderMinutes'] as num?)?.toInt() ?? 10 * 60,
        christmasEve:
            DayOff.byName(j['christmasEve']) ?? _legacyDayOff(j),
        newYearsEve: DayOff.byName(j['newYearsEve']) ?? _legacyDayOff(j),
        autoBreak: j['autoBreak'] as bool? ?? false,
        autoBreakMinutes: (j['autoBreakMinutes'] as num?)?.toInt() ?? 12 * 60,
        autoBreakLength: (j['autoBreakLength'] as num?)?.toInt() ?? 30,
        breakReminder: j['breakReminder'] as bool? ?? false,
        breakReminderFrom:
            (j['breakReminderFrom'] as num?)?.toInt() ?? 12 * 60,
        breakReminderUntil:
            (j['breakReminderUntil'] as num?)?.toInt() ?? 13 * 60,
        breakReminderLength:
            (j['breakReminderLength'] as num?)?.toInt() ?? 30,
        labourLaw: j['labourLaw'] as bool? ?? false,
        labourLawMaxDay: j['labourLawMaxDay'] as bool? ?? true,
        labourLawRest: j['labourLawRest'] as bool? ?? true,
        labourLawBreaks: j['labourLawBreaks'] as bool? ?? true,
        labourLawDeductBreaks: j['labourLawDeductBreaks'] as bool? ?? false,
        projectBooking: j['projectBooking'] as bool? ?? false,
        defaultProjectName: switch (j['defaultProjectName']) {
          final String n when n.trim().isNotEmpty => n.trim(),
          _ => null,
        },
        resumeLastProject: j['resumeLastProject'] as bool? ?? true,
        weekdayProjects: {
          for (final e in ((j['weekdayProjects'] as Map?) ?? const {}).entries)
            if (int.tryParse('${e.key}') case final wd? when wd >= 1 && wd <= 7)
              if (e.value case final String p when p.isNotEmpty) wd: p,
        },
        projectOrder: [
          for (final id in (j['projectOrder'] as List?) ?? const [])
            if (id case final String p when p.isNotEmpty) p,
        ],
        projectColors: j['projectColors'] as bool? ?? false,
        projectColorMap: {
          for (final e in ((j['projectColorMap'] as Map?) ?? const {}).entries)
            if (e.key case final String id when id.isNotEmpty)
              if (e.value case final int c
                  when c >= 0 && c < projectColorCount)
                id: c,
        },
        archivedProjects: {
          for (final id in (j['archivedProjects'] as List?) ?? const [])
            if (id case final String p when p.isNotEmpty) p,
        }.toList()
          ..sort(),
        projectGrouping: j['projectGrouping'] as bool? ?? false,
        projectGroups: _readGroups(j['projectGroups']),
        projectBudgeting: j['projectBudgeting'] as bool? ?? false,
        projectBudgets: {
          for (final e in ((j['projectBudgets'] as Map?) ?? const {}).entries)
            if ((e.key, e.value)
                case (final String id, final int m)
                when m > 0 && m <= maxProjectBudgetMinutes)
              id: m,
        },
        periods: [
          for (final p in (j['periods'] as List?) ?? const [])
            SettingsPeriod.fromJson(p as Map<String, dynamic>),
        ]..sort((a, b) => a.until.compareTo(b.until)),
        vacationEntitlement: {
          for (final e in _readYearMap(j['vacationEntitlement']).entries)
            if (e.value >= 0) e.key: e.value,
        },
        vacationCarryOver: _readYearMap(j['vacationCarryOver']),
        vacationExpiry: j['vacationExpiry'] as String? ?? defaultVacationExpiry,
      );

  /// Frühere Versionen kannten nur einen Schalter für beide Tage
  /// (`halfHolidays`: `true` = halb, `false` = ganz frei).
  static DayOff _legacyDayOff(Map<String, dynamic> j) =>
      j['halfHolidays'] == false ? DayOff.full : DayOff.half;
}

/// Frühere Berechnungs-Einstellungen, gültig für alle Tage bis
/// einschließlich [until] (bzw. seit dem vorigen Zeitraum).
class SettingsPeriod {
  SettingsPeriod(DateTime until, this.values) : until = dayOf(until);

  final DateTime until;

  /// Werte von [Settings.periodFields] (fehlende als `null`).
  final Map<String, dynamic> values;

  Map<String, dynamic> toJson() => {'until': dayKey(until), 'values': values};

  factory SettingsPeriod.fromJson(Map<String, dynamic> j) {
    final values = Map<String, dynamic>.from(j['values'] as Map);
    // Zeiträume aus früheren Versionen: `halfHolidays` übertragen, sonst
    // gälten dort die aktuellen Werte.
    if (values.containsKey('halfHolidays')) {
      final legacy = Settings._legacyDayOff(values).name;
      values.remove('halfHolidays');
      values.putIfAbsent('christmasEve', () => legacy);
      values.putIfAbsent('newYearsEve', () => legacy);
    }
    return SettingsPeriod(DateTime.parse(j['until'] as String), values);
  }
}

/// Ein Abschnitt der Berechnungs-Einstellungen von [from] bis [until]
/// (jeweils einschließlich; `null` = ohne Grenze), siehe [Settings.segments].
class SettingsSegment {
  SettingsSegment(this.from, this.until, this.values);

  DateTime? from;
  DateTime? until;

  /// Werte von [Settings.periodFields].
  Map<String, dynamic> values;
}

/// Ein Arbeitszeitmodell (Wochen-/Tagesstunden, Arbeitstage), gültig von
/// [from] (`null` = seit Erfassungsbeginn) bis [until] (`null` = offen).
class WorkTimeModel {
  const WorkTimeModel(this.from, this.until, this.settings);

  final DateTime? from;
  final DateTime? until;

  /// Einstellungen mit den Werten des Modells.
  final Settings settings;

  /// Gilt das Modell am [day]?
  bool covers(DateTime day) {
    final d = dayOf(day);
    return (from == null || !d.isBefore(from!)) &&
        (until == null || !d.isAfter(until!));
  }
}

/// Liest [Settings.projectGroups]: Ungültiges und doppelte IDs werden
/// übergangen, und jedes Projekt gehört nur zur ersten Gruppe, die es nennt.
List<ProjectGroup> _readGroups(Object? json) {
  final out = <ProjectGroup>[];
  final seen = <String>{};
  for (final j in (json as List?) ?? const []) {
    final g = ProjectGroup.tryFromJson(j);
    if (g == null || out.any((o) => o.id == g.id)) continue;
    g.projects.removeWhere((p) => !seen.add(p));
    out.add(g);
  }
  return out;
}

class AppData {
  AppData({
    required this.sessions,
    required this.absences,
    required this.settings,
    List<Absence>? closures,
    List<Project>? projects,
  })  : closures = closures ?? [],
        projects = projects ?? [];

  final List<WorkSession> sessions;
  final List<Absence> absences;

  /// Schulferien und Schließzeiten ([AbsenceType.closure]): Markierungen im
  /// Kalender ohne Wirkung auf das Stundenkonto.
  final List<Absence> closures;

  /// Angelegte Projekte in der eingestellten Reihenfolge (siehe
  /// [sortProjects]) – ohne das Standardprojekt.
  final List<Project> projects;
  Settings settings;

  /// Bringt [projects] in die Reihenfolge von [Settings.projectOrder].
  void sortProjectList() => sortProjects(projects, settings.projectOrder);

  /// Projekt mit der ID [id]; `null` = Standardprojekt – auch für ein
  /// inzwischen gelöschtes Projekt.
  Project? projectById(String? id) {
    if (id == null) return null;
    for (final p in projects) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Die Gruppen, die gelten: [Settings.projectGroups], solange Gruppen
  /// eingeschaltet sind ([Settings.projectGrouping]) – sonst keine. Alles,
  /// was anzeigt oder rechnet, geht hierüber.
  List<ProjectGroup> get groups =>
      settings.projectBooking && settings.projectGrouping
          ? settings.projectGroups
          : const [];

  /// Gruppe mit der ID [id] – auch bei ausgeschalteten Gruppen.
  ProjectGroup? groupById(String? id) {
    if (id == null) return null;
    for (final g in settings.projectGroups) {
      if (g.id == id) return g;
    }
    return null;
  }

  /// Gruppe des Projekts [id]; `null` = ohne Gruppe (immer beim
  /// Standardprojekt, bei gelöschten Projekten und bei ausgeschalteten
  /// Gruppen).
  ProjectGroup? groupOf(String? id) {
    final p = projectById(id);
    if (p == null) return null;
    for (final g in groups) {
      if (g.projects.contains(p.id)) return g;
    }
    return null;
  }

  /// Projekte gegliedert, wie sie überall aufgelistet werden: zuerst die
  /// ohne Gruppe (`group` `null`), dann je Gruppe – jeweils in der
  /// Reihenfolge von [projects]. Archivierte nur mit [archived] bzw. als
  /// [keep] (siehe [selectableProjects]); Abschnitte ohne Projekte nur mit
  /// [empty].
  List<({ProjectGroup? group, List<Project> projects})> projectSections(
      {String? keep, bool archived = false, bool empty = false}) {
    final shown = [
      for (final p in projects)
        if (archived ? isArchived(p.id) : p.id == keep || !isArchived(p.id))
          (p, groupOf(p.id)),
    ];
    return [
      for (final g in [null, ...groups])
        (
          group: g,
          projects: [for (final (p, pg) in shown) if (pg?.id == g?.id) p],
        ),
    ].where((s) => empty || s.projects.isNotEmpty).toList();
  }

  /// Schattierung des Projekts [id] innerhalb der Farbe seiner Gruppe (0 bis
  /// [projectShadeCount] − 1): die beim Aufnehmen vergebene
  /// ([ProjectGroup.shades]); fehlt sie, nach seinem Platz in der Gruppe.
  /// Ohne Gruppe 0.
  int projectShade(String? id) {
    final g = groupOf(id);
    if (g == null) return 0;
    return g.shades[id] ?? g.projects.indexOf(id!) % projectShadeCount;
  }

  /// Schattierung für ein Projekt, das neu in die Gruppe [g] kommt: die,
  /// die bisher die wenigsten ihrer Projekte tragen (bei Gleichstand die
  /// vordere).
  int nextShade(ProjectGroup g) {
    final used = List.filled(projectShadeCount, 0);
    for (final p in g.projects) {
      if (projectById(p) == null) continue;
      used[g.shades[p] ?? g.projects.indexOf(p) % projectShadeCount]++;
    }
    var best = 0;
    for (var s = 1; s < projectShadeCount; s++) {
      if (used[s] < used[best]) best = s;
    }
    return best;
  }

  /// Prüft den Namen [name] für die Gruppe [id]. Gibt eine Fehlermeldung
  /// zurück oder `null`, wenn er passt.
  String? validateGroupName(String name, {required String id}) {
    final n = name.trim();
    if (n.isEmpty) return 'Bitte einen Namen angeben.';
    if (n.length > maxProjectNameLength) {
      return 'Höchstens $maxProjectNameLength Zeichen.';
    }
    final lower = n.toLowerCase();
    return settings.projectGroups
            .any((g) => g.id != id && g.name.toLowerCase() == lower)
        ? 'Diesen Namen gibt es schon.'
        : null;
  }

  /// Ist das Projekt [id] archiviert? (Nie das Standardprojekt.)
  bool isArchived(String? id) =>
      id != null && settings.archivedProjects.contains(id);

  /// Projekte, die nicht archiviert sind – in der Reihenfolge von
  /// [projects].
  List<Project> get activeProjects =>
      [for (final p in projects) if (!isArchived(p.id)) p];

  /// Stundenbudget des Projekts [id] ([Settings.projectBudgets]) – `null`
  /// ohne Budget, beim Standardprojekt und wenn Projekte oder Budgets
  /// ([Settings.projectBudgeting]) ausgeschaltet sind.
  Duration? budgetOf(String? id) {
    if (!settings.projectBooking ||
        !settings.projectBudgeting ||
        projectById(id) == null) {
      return null;
    }
    final minutes = settings.projectBudgets[id];
    return minutes == null ? null : Duration(minutes: minutes);
  }

  /// Archivierte Projekte – in der Reihenfolge von [projects].
  List<Project> get archivedProjectList =>
      [for (final p in projects) if (isArchived(p.id)) p];

  /// Projekte, die zur Wahl stehen: die nicht archivierten – und [keep],
  /// auch wenn es archiviert ist (das Projekt, auf das eine Arbeitszeit
  /// schon gebucht ist, muss in ihrer Auswahl stehen bleiben). Gegliedert
  /// wie [projectSections]: erst die ohne Gruppe, dann je Gruppe.
  List<Project> selectableProjects({String? keep}) =>
      [for (final s in projectSections(keep: keep)) ...s.projects];

  /// Wie [projectById], aber `null` (Standardprojekt) auch für ein
  /// archiviertes Projekt – für alles, was neu gebucht wird.
  Project? activeProjectById(String? id) =>
      isArchived(id) ? null : projectById(id);

  /// Sind [a] und [b] auf dasselbe Projekt gebucht? (Gelöschte Projekte
  /// zählen wie das Standardprojekt.)
  bool sameProject(WorkSession a, WorkSession b) =>
      projectById(a.projectId)?.id == projectById(b.projectId)?.id;

  /// Name des Projekts [id] bzw. des Standardprojekts.
  String projectName(String? id) =>
      projectById(id)?.name ??
      settings.defaultProjectName ??
      fallbackProjectName;

  /// Werden Projektfarben angezeigt? Nur, wenn es außer dem Standardprojekt
  /// weitere Projekte gibt – sonst gäbe es nichts zu unterscheiden.
  bool get showProjectColors =>
      settings.projectBooking && settings.projectColors && projects.isNotEmpty;

  /// Platz des Projekts [id] in der Palette; `null` für das Standardprojekt
  /// (auch für ein gelöschtes Projekt) – es trägt die Grundfarbe der App.
  /// In einer Gruppe gilt deren Farbe ([groupColorIndex]); die Projekte
  /// unterscheiden sich dann in der Schattierung ([projectShade]).
  int? projectColorIndex(String? id) {
    final p = projectById(id);
    if (p == null) return null;
    if (groupOf(p.id) case final g?) return groupColorIndex(g);
    return settings.projectColorMap[p.id] ?? fallbackProjectColor(p.id);
  }

  /// Platz der Gruppe [g] in der Palette.
  int groupColorIndex(ProjectGroup g) => g.color ?? fallbackProjectColor(g.id);

  /// Farbe für ein neues Projekt oder eine neue Gruppe: der Platz der
  /// Palette, den bisher die wenigsten Gruppen und Projekte ohne Gruppe
  /// belegen (bei Gleichstand der vordere) – so bleiben sie möglichst gut
  /// unterscheidbar. [except] (Projekt oder Gruppe) zählt nicht mit. Ohne
  /// gespeicherte Farbe zählt die angezeigte Ersatzfarbe – außer mit
  /// [assignedOnly] (beim Vergeben an alle, [assignProjectColors]: Die
  /// Ersatzfarben werden dabei ohnehin abgelöst).
  int nextProjectColor({String? except, bool assignedOnly = false}) {
    final used = List.filled(projectColorCount, 0);
    for (final g in groups) {
      if (g.id == except || (assignedOnly && g.color == null)) continue;
      used[groupColorIndex(g)]++;
    }
    // Archivierte geben ihre Farbe frei: Sie tauchen kaum noch auf.
    for (final p in activeProjects) {
      if (p.id == except || groupOf(p.id) != null) continue;
      final c = settings.projectColorMap[p.id] ??
          (assignedOnly ? null : fallbackProjectColor(p.id));
      if (c != null) used[c]++;
    }
    var best = 0;
    for (var c = 1; c < projectColorCount; c++) {
      if (used[c] < used[best]) best = c;
    }
    return best;
  }

  /// Weist jeder Gruppe und jedem Projekt ohne Farbe eine zu
  /// ([nextProjectColor]), in der Reihenfolge der Liste. Gibt zurück, ob
  /// sich etwas geändert hat.
  bool assignProjectColors() {
    var changed = false;
    for (final g in settings.projectGroups) {
      if (g.color != null) continue;
      g.color = nextProjectColor(assignedOnly: true);
      changed = true;
    }
    for (final p in projects) {
      if (settings.projectColorMap.containsKey(p.id)) continue;
      settings.projectColorMap[p.id] = nextProjectColor(assignedOnly: true);
      changed = true;
    }
    return changed;
  }

  /// Zuletzt beendete Arbeitszeit am Tag von [now].
  WorkSession? _lastEndedOn(DateTime now) {
    final today = dayOf(now);
    WorkSession? last;
    for (final s in sessions) {
      final end = s.end;
      if (end == null || dayOf(end) != today) continue;
      if (last == null || end.isAfter(last.end!)) last = s;
    }
    return last;
  }

  /// Projekt, in dem nach einer Pause weitergearbeitet wird: das der zuletzt
  /// beendeten Arbeitszeit am Tag von [now] (`null` = Standardprojekt, auch
  /// wenn heute noch nichts erfasst ist oder es inzwischen archiviert ist).
  String? resumeProjectId(DateTime now) =>
      activeProjectById(_lastEndedOn(now)?.projectId)?.id;

  /// Standardprojekt des Wochentags von [day] ([Settings.weekdayProjects]);
  /// `null` = das allgemeine Standardprojekt – auch wenn es das gewählte
  /// Projekt nicht mehr gibt oder nicht auf Projekte gebucht wird.
  String? dayProjectId(DateTime day) => !settings.projectBooking
      ? null
      : activeProjectById(settings.weekdayProjects[day.weekday])?.id;

  /// Projekt für einen Start ohne ausdrückliche Auswahl (`null` =
  /// Standardprojekt):
  ///
  ///  * nach einer Pause das Projekt der letzten Arbeitszeit des Tages –
  ///    außer das ist ausgeschaltet ([Settings.resumeLastProject]) oder heute
  ///    wurde schon „Feierabend“ gewählt ([stoppedToday]),
  ///  * sonst das Standardprojekt des Wochentags ([dayProjectId]).
  ///
  /// Ein archiviertes Projekt zählt dabei wie ein gelöschtes: Es beginnt im
  /// Standardprojekt. Wird nicht auf Projekte gebucht, immer `null`. Die
  /// Android-Benachrichtigung (TrackingStore.kt) und das Widget machen
  /// dasselbe.
  String? autoProjectId(DateTime now, {required bool stoppedToday}) {
    if (!settings.projectBooking) return null;
    if (settings.resumeLastProject && !stoppedToday) {
      final last = _lastEndedOn(now);
      if (last != null) return activeProjectById(last.projectId)?.id;
    }
    return dayProjectId(now);
  }

  /// Arbeitszeiten, die auf ein angelegtes Projekt gebucht sind – mit [only]
  /// nur die auf dieses Projekt. (Das Standardprojekt zählt nicht.)
  int bookedOnProjects({String? only}) => sessions.where((s) {
        final p = projectById(s.projectId);
        return p != null && (only == null || p.id == only);
      }).length;

  /// Schreibt bei allen Arbeitszeiten, die auf ein angelegtes Projekt
  /// gebucht sind (mit [only] nur bei denen dieses Projekts), den
  /// Projektnamen als Zeile „Projekt: Name“ vor die Notiz – damit er
  /// erhalten bleibt, wenn das Projekt gelöscht oder das Buchen auf Projekte
  /// ausgeschaltet wird. Steht die Zeile schon da, bleibt die Notiz, wie sie
  /// ist. Passt die Zeile nicht mehr in die Notiz ([maxNoteLength]), bleibt
  /// diese ebenfalls unverändert – die Notiz des Nutzers wird nie gekürzt.
  /// Gibt zurück, wie viele Arbeitszeiten geändert und wie viele deshalb
  /// übersprungen wurden.
  ({int changed, int skipped}) writeProjectNotes({String? only}) {
    var changed = 0, skipped = 0;
    for (final s in sessions) {
      final p = projectById(s.projectId);
      if (p == null || (only != null && p.id != only)) continue;
      final line = 'Projekt: ${p.name}';
      final note = s.note?.trim() ?? '';
      if (note.split('\n').any((l) => l.trim() == line)) continue;
      final joined = note.isEmpty ? line : '$line\n$note';
      // Länger passte die Arbeitszeit nicht mehr sicher in einen
      // Sync-Datensatz.
      if (joined.length > maxNoteLength) {
        skipped++;
        continue;
      }
      s.note = joined;
      changed++;
    }
    return (changed: changed, skipped: skipped);
  }

  /// Prüft den Namen [name] für das Projekt [id] (`null` = Standardprojekt).
  /// Gibt eine Fehlermeldung zurück oder `null`, wenn er passt.
  String? validateProjectName(String name, {required String? id}) {
    final n = name.trim();
    if (n.isEmpty) return 'Bitte einen Namen angeben.';
    if (n.length > maxProjectNameLength) {
      return 'Höchstens $maxProjectNameLength Zeichen.';
    }
    final lower = n.toLowerCase();
    final taken = (id != null && projectName(null).toLowerCase() == lower) ||
        projects.any((p) => p.id != id && p.name.toLowerCase() == lower);
    return taken ? 'Diesen Namen gibt es schon.' : null;
  }

  WorkSession? get running {
    for (final s in sessions) {
      if (s.isRunning) return s;
    }
    return null;
  }

  /// Es wird immer nur eine Zeit gleichzeitig erfasst. Wurde die
  /// Zeiterfassung auf zwei Geräten gestartet, bevor der Sync den Stand des
  /// anderen kannte, gewinnt die zuerst gestartete. Für eine Arbeitszeit, die
  /// beginnt, während eine früher gestartete noch läuft bzw. lief, gilt:
  ///
  ///  * Läuft sie noch, ist sie ein doppelter Start und wird entfernt. Was
  ///    das andere Gerät inzwischen gemacht hat – Pause, erneuter Start,
  ///    Feierabend – bleibt so erhalten. Ihre Notiz wandert in die gewinnende.
  ///  * Ist sie beendet, zählt ihr Ende: Sie beginnt erst nach den
  ///    Arbeitszeiten, mit denen sie sich überschneidet. Reicht sie nicht
  ///    darüber hinaus, wird sie entfernt. So geht keine erfasste Zeit
  ///    verloren, z. B. wenn ein Gerät mit eigener Erfassung dem Sync beitritt.
  ///
  /// Wird auf Projekte gebucht, fasst das vorab beendete Arbeitszeiten
  /// desselben Projekts, die sich überschneiden, zu einem Block zusammen.
  ///
  /// Bei gleichem Start entscheidet die ID, damit alle Geräte dasselbe
  /// Ergebnis erhalten. [onDropped] erfährt jede entfernte Arbeitszeit (im
  /// Zustand vor dem Entfernen). Gibt `true` zurück, wenn etwas geändert
  /// wurde.
  ///
  /// Das alles gilt nur für doppelte Starts am selben Tag. Eine Arbeitszeit,
  /// die noch läuft bzw. lief, als an einem späteren Tag eine weitere begann,
  /// ist dagegen veraltet (z. B. ein seit Tagen offener Browser-Tab, dessen
  /// Stand nie beim Sync ankam) – als „zuerst gestartete“ würde sie alle
  /// seither erfassten Arbeitszeiten verdrängen. Sie endet deshalb mit dem
  /// Beginn der nächsten Arbeitszeit, alle späteren bleiben unverändert.
  /// [onStaleEnded] erfährt sie im Zustand davor.
  bool resolveOverlaps({
    void Function(WorkSession dropped)? onDropped,
    void Function(WorkSession stale)? onStaleEnded,
  }) {
    bool overlaps(WorkSession a, DateTime start, DateTime? end) =>
        (a.end == null || start.isBefore(a.end!)) &&
        (end == null || a.start.isBefore(end));

    void mergeNote(WorkSession from, WorkSession into) {
      final note = from.note?.trim();
      if (note == null || note.isEmpty || (into.note ?? '').contains(note)) {
        return;
      }
      into.note = [
        if (into.note != null && into.note!.trim().isNotEmpty) into.note!,
        note,
      ].join('\n');
    }

    final ordered = [...sessions]..sort((a, b) {
        final c = a.start.compareTo(b.start);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    final dropped = <WorkSession>{};

    // 0. Veraltete Arbeitszeiten beenden, bevor sie als „zuerst gestartet“
    //    gewinnen können.
    var staleEnded = false;
    for (var i = 0; i + 1 < ordered.length; i++) {
      final s = ordered[i];
      final day = dayOf(s.start);
      // Endet am selben Tag: kann in keinen späteren Tag hineinreichen.
      if (s.end != null && !dayOf(s.end!).isAfter(day)) continue;
      var stale = false;
      for (var j = i + 1; j < ordered.length; j++) {
        final later = ordered[j];
        if (s.end != null && !later.start.isBefore(s.end!)) break;
        if (dayOf(later.start).isAfter(day)) {
          stale = true;
          break;
        }
      }
      if (!stale) continue;
      staleEnded = true;
      final next = ordered[i + 1];
      if (next.start.isAfter(s.start)) {
        onStaleEnded?.call(s.copy());
        s.end = next.start;
      } else {
        // Gleicher Beginn: Es bliebe nichts übrig.
        dropped.add(s);
        onDropped?.call(s.copy());
        mergeNote(s, next);
      }
    }
    if (dropped.isNotEmpty) ordered.removeWhere(dropped.contains);

    // Mit Projekten: Beendete Arbeitszeiten desselben Projekts, die sich
    // überschneiden, werden zu einem Block zusammengefasst – die zuerst
    // begonnene reicht bis zum spätesten Ende, die anderen entfallen (ihre
    // Notiz wandert mit). Laufende bleiben außen vor: Dort gilt weiter
    // „die zuerst gestartete gewinnt“, damit Pause und Feierabend des
    // anderen Geräts erhalten bleiben.
    var merged = false;
    if (settings.projectBooking) {
      final blocks = <String?, WorkSession>{};
      for (final s in ordered) {
        if (s.end == null) continue;
        final block = blocks[s.projectId];
        // Nur zusammenfassen, wenn im neuen Block keine Arbeitszeit eines
        // anderen Projekts und keine laufende liegt – sonst gilt wie bisher
        // „die zuerst gestartete gewinnt“, und deren Zeit bleibt erhalten.
        bool blocked(DateTime end) => ordered.any((o) =>
            !identical(o, block) &&
            !identical(o, s) &&
            !dropped.contains(o) &&
            (o.end == null || o.projectId != s.projectId) &&
            overlaps(o, block!.start, end));
        if (block != null &&
            s.start.isBefore(block.end!) &&
            !blocked(s.end!.isAfter(block.end!) ? s.end! : block.end!)) {
          onDropped?.call(s.copy());
          if (s.end!.isAfter(block.end!)) block.end = s.end;
          mergeNote(s, block);
          dropped.add(s);
          merged = true;
        } else {
          blocks[s.projectId] = s;
        }
      }
      if (merged) ordered.removeWhere(dropped.contains);
    }

    // 1. Nach Start: Wer beginnt, während eine behaltene Arbeitszeit läuft
    //    bzw. lief, ist ein doppelter Start und wird zurückgestellt.
    final kept = <WorkSession>[];
    final duplicates = <(WorkSession, WorkSession)>[];
    for (final s in ordered) {
      // Die behaltenen überschneiden sich nicht und sind nach Start sortiert:
      // Nur die letzte kann noch laufen bzw. über s.start hinausreichen.
      final last = kept.lastOrNull;
      final winner =
          last != null && overlaps(last, s.start, null) ? last : null;
      if (winner == null) {
        kept.add(s);
      } else {
        duplicates.add((s, winner));
      }
    }
    if (duplicates.isEmpty && !staleEnded && !merged) return false;

    // 2. Doppelte Starts weichen allen anderen Arbeitszeiten: Laufende
    //    entfallen; beendete beginnen erst nach dem Ende der letzten, mit der
    //    sie sich überschneiden (so bleiben deren Pausen erhalten).
    for (final (s, winner) in duplicates) {
      final others = kept
          .where((k) => overlaps(k, s.start, s.end))
          .toList();
      DateTime? newStart;
      if (s.end != null && others.every((k) => k.end != null)) {
        newStart = others
            .map((k) => k.end!)
            .fold<DateTime>(s.start, (a, b) => b.isAfter(a) ? b : a);
      }
      if (newStart != null && newStart.isBefore(s.end!)) {
        s.start = newStart;
        kept.add(s);
        continue;
      }
      dropped.add(s);
      onDropped?.call(s.copy());
      mergeNote(s, winner);
    }
    sessions
      ..removeWhere(dropped.contains)
      ..sort((a, b) => a.start.compareTo(b.start));
    return true;
  }
}

/// Längste Arbeitszeit, die als „über Mitternacht“ gilt; längere Angaben
/// mit Ende vor Beginn sind eher Tippfehler.
const maxOvernight = Duration(hours: 16);

/// Prüft eine bearbeitete oder neue Arbeitszeit [s] gegen [data] (ohne sie
/// selbst). [original] ist der Stand beim Öffnen des Editors (`null` = neu):
/// Wurde die Arbeitszeit inzwischen anderswo geändert (Benachrichtigung,
/// Tray, anderes Gerät), wird nicht überschrieben.
/// Gibt eine Fehlermeldung zurück oder `null`, wenn alles passt.
String? validateSession(AppData data, WorkSession s, DateTime now,
    {WorkSession? original}) {
  if (original != null) {
    final current = data.sessions.where((x) => x.id == s.id).firstOrNull;
    if (current == null) {
      return 'Die Arbeitszeit wurde inzwischen gelöscht.';
    }
    if (current.start != original.start || current.end != original.end) {
      return current.isRunning == original.isRunning
          ? 'Die Arbeitszeit wurde inzwischen geändert. Bitte erneut öffnen.'
          : current.isRunning
              ? 'Die Arbeitszeit wurde inzwischen fortgesetzt. Bitte erneut öffnen.'
              : 'Die Arbeitszeit wurde inzwischen beendet. Bitte erneut öffnen.';
    }
  }
  final times = validateTimes(s, now);
  if (times != null) return times;
  final end = s.end;
  if (end == null) {
    final other = data.running;
    if (other != null && other.id != s.id) {
      return 'Es läuft bereits eine andere Arbeitszeit.';
    }
  }
  for (final o in data.sessions) {
    if (o.id == s.id) continue;
    final oEnd = o.end ?? now;
    final thisEnd = end ?? now;
    if (s.start.isBefore(oEnd) && thisEnd.isAfter(o.start)) {
      return 'Überschneidet sich mit ${_hm(o.start)}–'
          '${o.end == null ? 'jetzt' : _hm(o.end!)}.';
    }
  }
  return null;
}

/// Mit Projekten ([Settings.projectBooking]): Überschneidet sich die neue
/// oder bearbeitete Arbeitszeit [s] mit Arbeitszeiten desselben Projekts,
/// werden sie zu einem Block zusammengefasst – [s] reicht dann vom frühesten
/// Beginn bis zum spätesten Ende (läuft eine davon noch, läuft auch der
/// Block) und übernimmt deren Notizen. Gibt die aufgegangenen Arbeitszeiten
/// zurück; sie sind danach aus [s] herauszunehmen bzw. zu löschen. Andere
/// Projekte bleiben unberührt – eine Überschneidung mit ihnen meldet weiter
/// [validateSession]. Direkt aneinandergrenzende Zeiten (z. B. nach
/// „Aufteilen“) gelten nicht als Überschneidung. Ist [s] für sich schon
/// ungültig (siehe [validateTimes]), wird nichts zusammengefasst – sonst
/// würde z. B. ein Tippfehler im Ende vom Block überdeckt.
List<WorkSession> mergeSameProject(AppData data, WorkSession s, DateTime now) {
  if (!data.settings.projectBooking) return const [];
  if (validateTimes(s, now) != null) return const [];
  final absorbed = <WorkSession>[];
  // Ein Durchgang genügt bei überschneidungsfreien Daten; zur Sicherheit
  // wiederholen, bis nichts mehr hinzukommt.
  for (var found = true; found;) {
    found = false;
    for (final o in data.sessions) {
      if (o.id == s.id || o.projectId != s.projectId) continue;
      if (absorbed.any((a) => a.id == o.id)) continue;
      final oEnd = o.end ?? now;
      final thisEnd = s.end ?? now;
      if (!(s.start.isBefore(oEnd) && thisEnd.isAfter(o.start))) continue;
      absorbed.add(o);
      found = true;
      if (o.start.isBefore(s.start)) s.start = o.start;
      if (o.end == null || s.end == null) {
        s.end = null;
      } else if (o.end!.isAfter(s.end!)) {
        s.end = o.end;
      }
    }
  }
  if (absorbed.isEmpty) return const [];
  // Notizen in zeitlicher Reihenfolge, ohne doppelte.
  final notes = <String>[];
  for (final n in [
    s.note,
    ...(absorbed.toList()..sort((a, b) => a.start.compareTo(b.start)))
        .map((a) => a.note),
  ]) {
    final t = n?.trim();
    if (t != null && t.isNotEmpty && !notes.any((x) => x.contains(t))) {
      notes.add(t);
    }
  }
  s.note = notes.isEmpty ? null : notes.join('\n');
  return absorbed;
}

/// Prüft Beginn und Ende von [s] für sich (ohne andere Arbeitszeiten).
String? validateTimes(WorkSession s, DateTime now) {
  if (s.start.isAfter(now)) return 'Beginn liegt in der Zukunft.';
  final end = s.end;
  if (end != null) {
    if (!end.isAfter(s.start)) return 'Ende muss nach dem Beginn liegen.';
    if (end.isAfter(now)) return 'Ende liegt in der Zukunft.';
  }
  return null;
}

String _hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Trägt [a] in [absences] ein (ersetzt eine mit gleicher ID). Andere
/// Abwesenheiten, die sich mit [a] überschneiden, weichen: Sie werden
/// gekürzt, ganz überdeckte entfernt, und liegt [a] mitten darin, wird sie
/// in zwei Teile geteilt (z. B. krank mitten im Urlaub – die Urlaubstage
/// werden so wieder gutgeschrieben). Gibt die neue Liste zurück, sortiert
/// wie gespeichert (neueste zuerst).
List<Absence> fitAbsence(List<Absence> absences, Absence a,
    {String Function() idFor = newId}) {
  final out = <Absence>[];
  DateTime prev(DateTime d) => DateTime(d.year, d.month, d.day - 1);
  DateTime next(DateTime d) => DateTime(d.year, d.month, d.day + 1);
  for (final o in absences) {
    if (o.id == a.id) continue;
    if (o.to.isBefore(a.from) || o.from.isAfter(a.to)) {
      out.add(o);
      continue;
    }
    Absence part(DateTime from, DateTime to, String id) => Absence(
        id: id, type: o.type, from: from, to: to, note: o.note);
    if (o.from.isBefore(a.from)) out.add(part(o.from, prev(a.from), o.id));
    if (o.to.isAfter(a.to)) {
      out.add(part(next(a.to), o.to,
          o.from.isBefore(a.from) ? idFor() : o.id));
    }
  }
  out.add(a);
  return out..sort((x, y) => y.from.compareTo(x.from));
}

/// Abwesenheiten, die [fitAbsence] für [a] ändern würde (zur Anzeige).
List<Absence> overlappingAbsences(List<Absence> absences, Absence a) => [
      for (final o in absences)
        if (o.id != a.id && !o.to.isBefore(a.from) && !o.from.isAfter(a.to)) o,
    ];
