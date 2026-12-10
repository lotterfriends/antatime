import 'models.dart';

/// Stand der automatischen Pause an einem Tag (nur dieses Gerät).
enum AutoBreakStep {
  /// Heute noch nicht pausiert.
  none,

  /// Pausiert; die Arbeitszeit wird am Ende der Pause fortgesetzt.
  paused,

  /// Für heute erledigt (fortgesetzt, oder der Nutzer hat selbst
  /// entschieden).
  done;

  static AutoBreakStep byName(String? name) =>
      values.where((v) => v.name == name).firstOrNull ?? none;
}

/// Beginn und Ende der automatischen Pause am Tag von [now].
(DateTime, DateTime) autoBreakWindow(Settings s, DateTime now) {
  final from = DateTime(now.year, now.month, now.day, s.autoBreakMinutes ~/ 60,
      s.autoBreakMinutes % 60);
  return (from, from.add(Duration(minutes: s.autoBreakLength)));
}

/// Arbeitszeit von heute, die vor dem Pausenbeginn [from] begann und über
/// ihn hinaus lief bzw. noch läuft.
WorkSession? _spanning(AppData data, DateTime today, DateTime from) =>
    data.sessions
        .where((x) =>
            dayOf(x.start) == today &&
            x.start.isBefore(from) &&
            (x.end == null || x.end!.isAfter(from)))
        .firstOrNull;

/// Würde [applyAutoBreak] jetzt etwas tun (Arbeitszeiten oder Stand
/// ändern)? Ändert [data] nicht – so lässt sich minütlich auf den Daten im
/// Speicher prüfen, statt jedes Mal frisch zu laden.
bool autoBreakPending(AppData data, DateTime now, AutoBreakStep step) {
  final s = data.settings;
  if (!s.autoBreak || s.autoBreakLength <= 0 || step == AutoBreakStep.done) {
    return false;
  }
  final (from, until) = autoBreakWindow(s, now);
  if (now.isBefore(from)) return false;
  if (step == AutoBreakStep.paused) return !now.isBefore(until);
  return _spanning(data, dayOf(now), from) != null;
}

/// Automatische Pause (siehe [Settings.autoBreak]) für den Tag von [now]
/// anwenden. [step] ist der bisherige Stand für heute.
///
///  * [AutoBreakStep.none]: Lief bzw. läuft ab heute vor Pausenbeginn eine
///    Arbeitszeit über den Pausenbeginn hinaus, endet sie dort. Auch
///    nachträglich – z. B. wenn die App zur Pausenzeit geschlossen war oder
///    die Zeit über die Android-Benachrichtigung gesteuert wurde. Ist die
///    Pause schon vorbei, geht es gleich mit dem Ende der Pause weiter (bis
///    zum ursprünglichen Ende bzw. laufend). Endete die Arbeitszeit von
///    selbst innerhalb der Pausenzeit, hat der Nutzer schon selbst Pause
///    gemacht – dann bleibt sie unverändert.
///  * [AutoBreakStep.paused]: Am Ende der Pause die Arbeitszeit fortsetzen –
///    außer der Nutzer hat inzwischen selbst gestartet oder „Feierabend“
///    gewählt ([stoppedToday]).
///
/// Gibt den neuen Stand zurück und ob [data] geändert wurde.
({AutoBreakStep step, bool changed}) applyAutoBreak(
  AppData data,
  DateTime now,
  AutoBreakStep step, {
  bool stoppedToday = false,
}) {
  final s = data.settings;
  if (!s.autoBreak || s.autoBreakLength <= 0 || step == AutoBreakStep.done) {
    return (step: step, changed: false);
  }
  final (from, until) = autoBreakWindow(s, now);
  if (now.isBefore(from)) return (step: step, changed: false);
  final today = dayOf(now);

  // Nach der Pause geht es im selben Projekt weiter.
  WorkSession resume(DateTime? end, String? projectId) => WorkSession(
      id: 'autobreak-${dayKey(today)}',
      start: until,
      end: end,
      projectId: projectId);

  void add(WorkSession x) => data.sessions
    ..add(x)
    ..sort((a, b) => a.start.compareTo(b.start));

  if (step == AutoBreakStep.none) {
    final spanning = _spanning(data, today, from);
    if (spanning == null) return (step: step, changed: false);
    final end = spanning.end;
    // Selbst pausiert, bevor die Pause vorbei war: nichts abschneiden.
    if (end != null && !end.isAfter(until)) {
      return (step: AutoBreakStep.done, changed: false);
    }
    spanning.end = from;
    if (end == null) {
      if (now.isBefore(until)) return (step: AutoBreakStep.paused, changed: true);
      add(resume(null, spanning.projectId));
    } else if (end.isAfter(until)) {
      add(resume(end, spanning.projectId));
    }
    return (step: AutoBreakStep.done, changed: true);
  }

  // Pausiert: am Ende der Pause fortsetzen.
  if (now.isBefore(until)) return (step: step, changed: false);
  final userDecided = stoppedToday ||
      data.running != null ||
      data.sessions.any((x) => !x.start.isBefore(from));
  if (!userDecided) {
    // Die zuletzt vor dem Ende der Pause beendete Arbeitszeit von heute –
    // nicht nur eine, die genau um [from] endet: Der Beginn der Pause kann
    // inzwischen verlegt worden sein.
    WorkSession? paused;
    for (final x in data.sessions) {
      final end = x.end;
      if (end == null || end.isAfter(until) || end.isBefore(today)) continue;
      if (paused == null || end.isAfter(paused.end!)) paused = x;
    }
    add(resume(null, paused?.projectId));
  }
  return (step: AutoBreakStep.done, changed: !userDecided);
}
