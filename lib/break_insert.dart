import 'format.dart';
import 'models.dart';

/// Länge der vorgeschlagenen Pause beim Nacherfassen.
const defaultBreakLength = Duration(minutes: 30);

/// Teil von [s] am [day] (Mitternacht bis Mitternacht); eine laufende
/// Arbeitszeit reicht bis [now]. `null`, wenn nichts davon am Tag liegt.
(DateTime, DateTime)? _partOn(WorkSession s, DateTime day, DateTime now) {
  final dayEnd = DateTime(day.year, day.month, day.day + 1);
  final start = s.start.isBefore(day) ? day : s.start;
  final e = s.end ?? now;
  final end = e.isAfter(dayEnd) ? dayEnd : e;
  return end.isAfter(start) ? (start, end) : null;
}

/// Arbeitszeiten, die (auch nur teilweise) am [day] liegen, nach Beginn
/// sortiert.
List<WorkSession> sessionsOn(
        List<WorkSession> sessions, DateTime day, DateTime now) =>
    sessions.where((s) => _partOn(s, dayOf(day), now) != null).toList()
      ..sort((a, b) => a.start.compareTo(b.start));

/// Arbeitszeit am [day] (nur der Teil des Tages).
Duration workedOn(List<WorkSession> sessions, DateTime day, DateTime now) {
  var total = Duration.zero;
  for (final s in sessions) {
    final part = _partOn(s, dayOf(day), now);
    if (part != null) total += part.$2.difference(part.$1);
  }
  return total;
}

/// Vorschlag für eine nachzuerfassende Pause am [day]: [defaultBreakLength]
/// in der Mitte der längsten Arbeitszeit des Tages (auf ganze Minuten).
/// `null`, wenn keine länger als [defaultBreakLength] ist – dann muss die
/// Zeit von Hand angegeben werden.
(DateTime, DateTime)? defaultBreak(
    List<WorkSession> sessions, DateTime day, DateTime now) {
  (DateTime, DateTime)? longest;
  for (final s in sessions) {
    final part = _partOn(s, dayOf(day), now);
    if (part == null) continue;
    if (longest == null ||
        part.$2.difference(part.$1) > longest.$2.difference(longest.$1)) {
      longest = part;
    }
  }
  if (longest == null) return null;
  final length = longest.$2.difference(longest.$1);
  if (length <= defaultBreakLength) return null;
  final mid = longest.$1.add(length ~/ 2).subtract(defaultBreakLength ~/ 2);
  var from = DateTime(mid.year, mid.month, mid.day, mid.hour, mid.minute);
  // Abgerundet vor den Beginn gerutscht (Arbeitszeit kaum länger als die
  // Pause): eine Minute später.
  if (from.isBefore(longest.$1)) from = from.add(const Duration(minutes: 1));
  return (from, from.add(defaultBreakLength));
}

/// Ist die Pause [from] bis [to] zulässig? Gibt sonst die Fehlermeldung
/// zurück.
String? validateBreak(DateTime from, DateTime to, DateTime now) {
  if (!to.isAfter(from)) return 'Das Ende muss nach dem Beginn liegen.';
  if (to.isAfter(now)) return 'Die Pause liegt in der Zukunft.';
  return null;
}

/// Trägt die Pause [from] bis [to] in [sessions] ein und gibt die neue Liste
/// zurück ([sessions] bleibt unverändert). Arbeitszeiten, die in die Pause
/// fallen, werden
///
///  * getrennt, wenn die Pause mittendrin liegt (der zweite Teil bekommt
///    eine neue [id]; die Notiz bleibt beim ersten),
///  * verkürzt, wenn die Pause über Beginn oder Ende reicht,
///  * entfernt, wenn sie ganz in der Pause liegen.
///
/// Eine laufende Arbeitszeit läuft danach weiter (ab Pausenende). Gibt
/// `null` zurück, wenn in der Pause keine Arbeitszeit liegt.
List<WorkSession>? insertBreak(
  List<WorkSession> sessions,
  DateTime from,
  DateTime to, {
  String Function() id = newId,
}) {
  final out = <WorkSession>[];
  var changed = false;
  for (final s in sessions) {
    final end = s.end;
    final overlaps =
        s.start.isBefore(to) && (end == null || end.isAfter(from));
    if (!overlaps) {
      out.add(s.copy());
      continue;
    }
    changed = true;
    final before = s.start.isBefore(from);
    final after = end == null || end.isAfter(to);
    if (before) out.add(s.copy()..end = from);
    if (after) {
      out.add(before
          ? WorkSession(
              id: id(), start: to, end: end, projectId: s.projectId)
          : (s.copy()..start = to));
    }
  }
  if (!changed) return null;
  return out..sort((a, b) => a.start.compareTo(b.start));
}

/// Längen, die beim Erfassen einer Pause zur Schnellwahl stehen.
const breakLengths = [
  Duration(minutes: 15),
  Duration(minutes: 30),
  Duration(minutes: 45),
  Duration(hours: 1),
];

/// Darf die Pause zwischen [before] und [after] auf [from] bis [to] gelegt
/// werden? Sie muss innerhalb der beiden Arbeitszeiten bleiben, damit keine
/// von ihnen verschwindet. Gibt sonst die Fehlermeldung zurück.
String? validatePauseMove(WorkSession before, WorkSession after,
    DateTime from, DateTime to, DateTime now) {
  if (!to.isAfter(from)) return 'Das Ende muss nach dem Beginn liegen.';
  if (!from.isAfter(before.start)) {
    return 'Die Pause muss nach ${formatTime(before.start)} beginnen '
        '(Beginn der Arbeitszeit davor).';
  }
  final end = after.end;
  if (end == null) {
    if (to.isAfter(now)) return 'Die Pause liegt in der Zukunft.';
  } else if (!to.isBefore(end)) {
    return 'Die Pause muss vor ${formatTime(end)} enden '
        '(Ende der Arbeitszeit danach).';
  }
  return null;
}

/// Legt die Pause zwischen den Arbeitszeiten [beforeId] und [afterId] auf
/// [from] bis [to] und gibt die neue Liste zurück ([sessions] bleibt
/// unverändert): Die frühere endet dann um [from], die spätere beginnt um
/// [to]. Gibt `null` zurück, wenn eine der beiden fehlt.
List<WorkSession>? movePause(List<WorkSession> sessions, String beforeId,
    String afterId, DateTime from, DateTime to) {
  if (beforeId == afterId ||
      !sessions.any((s) => s.id == beforeId) ||
      !sessions.any((s) => s.id == afterId)) {
    return null;
  }
  return [
    for (final s in sessions)
      s.id == beforeId
          ? (s.copy()..end = from)
          : s.id == afterId
              ? (s.copy()..start = to)
              : s.copy(),
  ]..sort((a, b) => a.start.compareTo(b.start));
}

/// Schritte, um die sich der Beginn der laufenden Pause mit einem Tipp
/// vorverlegen lässt („Pause“ zu spät gedrückt).
const pauseBackdateSteps = [
  Duration(minutes: 10),
  Duration(minutes: 20),
  Duration(minutes: 30),
];

/// Die Arbeitszeit, mit deren Ende die laufende Pause begann: die zuletzt
/// beendete, wenn gerade keine läuft und sie heute endete. Sonst `null`.
WorkSession? pausedAfter(List<WorkSession> sessions, DateTime now) {
  WorkSession? last;
  for (final s in sessions) {
    final end = s.end;
    if (end == null) return null;
    if (last == null || end.isAfter(last.end!)) last = s;
  }
  final end = last?.end;
  if (end == null || end.isAfter(now) || dayOf(end) != dayOf(now)) return null;
  return last;
}

/// Darf die Pause nach [last] schon um [start] begonnen haben? Gibt sonst
/// die Fehlermeldung zurück.
String? validatePauseStart(WorkSession last, DateTime start, DateTime now) {
  if (start.isAfter(now)) return 'Die Pause liegt in der Zukunft.';
  if (!start.isAfter(last.start)) {
    return 'Die Pause muss nach ${formatTime(last.start)} beginnen '
        '(Beginn der Arbeitszeit).';
  }
  return null;
}
