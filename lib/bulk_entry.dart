import 'balance.dart';
import 'format.dart';
import 'models.dart';

/// Arbeitszeit und Pause, die beim Nacherfassen für mehrere Tage an jedem
/// Tag eingetragen werden – als Minuten seit Mitternacht.
class BulkTimes {
  const BulkTimes({
    required this.from,
    required this.to,
    this.breakFrom,
    this.breakTo,
  });

  /// Beginn und Ende der Arbeitszeit.
  final int from;
  final int to;

  /// Pause – beide `null`: keine.
  final int? breakFrom;
  final int? breakTo;

  bool get hasBreak => breakFrom != null && breakTo != null;

  /// Arbeitszeit je Tag (ohne Pause).
  Duration get worked => Duration(
      minutes: to - from - (hasBreak ? breakTo! - breakFrom! : 0));

  /// Passen die Zeiten zusammen? Gibt sonst die Fehlermeldung zurück.
  String? validate() {
    if (to <= from) return 'Ende muss nach dem Beginn liegen.';
    if (!hasBreak) return null;
    if (breakTo! <= breakFrom!) {
      return 'Das Ende der Pause muss nach ihrem Beginn liegen.';
    }
    if (breakFrom! <= from || breakTo! >= to) {
      return 'Die Pause muss innerhalb der Arbeitszeit liegen.';
    }
    return null;
  }
}

/// Längster Zeitraum, der sich auf einmal nacherfassen lässt – ein
/// Schutz vor einem versehentlich über Jahre gewählten Zeitraum.
const maxBulkDays = 92;

/// Ist der Zeitraum [from] bis [to] zulässig? Gibt sonst die Fehlermeldung
/// zurück.
String? validateBulkRange(DateTime from, DateTime to) {
  // Über UTC gezählt, damit die Zeitumstellung keinen Tag verschiebt.
  final days = DateTime.utc(to.year, to.month, to.day)
          .difference(DateTime.utc(from.year, from.month, from.day))
          .inDays +
      1;
  if (days < 1) return 'Das Ende des Zeitraums liegt vor dem Beginn.';
  if (days > maxBulkDays) {
    return 'Der Zeitraum darf höchstens $maxBulkDays Tage umfassen.';
  }
  return null;
}

/// Was das Nacherfassen für mehrere Tage ergäbe: die Tage, die erfasst
/// werden, die ausgelassenen mit Grund und die neuen Arbeitszeiten.
class BulkPlan {
  BulkPlan(this.days, this.skipped, this.sessions);

  final List<DateTime> days;
  final List<(DateTime, String)> skipped;
  final List<WorkSession> sessions;
}

/// Plant das Nacherfassen von [times] für jeden Tag von [from] bis [to]
/// (einschließlich), an dem noch nichts erfasst ist. Ausgelassen werden
///
///  * Tage mit Arbeitszeit (auch einer, die nur über Mitternacht hineinragt),
///  * mit [onlyWorkdays] Tage ohne Soll: freie Tage, Feiertage,
///    Abwesenheiten und Tage vor dem Erfassungsbeginn
///    ([Settings.startDate]),
///  * Tage, an denen die Zeiten noch in der Zukunft lägen.
///
/// Mit Pause entstehen je Tag zwei Arbeitszeiten. Bei eingeschalteten
/// Projekten bekommen sie das Standardprojekt des Wochentags
/// ([AppData.dayProjectId]) – wie eine einzeln nacherfasste Arbeitszeit.
BulkPlan planBulkEntry(
  BalanceCalculator calc,
  DateTime from,
  DateTime to,
  BulkTimes times, {
  bool onlyWorkdays = true,
  String Function() id = newId,
}) {
  final days = <DateTime>[];
  final skipped = <(DateTime, String)>[];
  final sessions = <WorkSession>[];
  final last = dayOf(to);
  for (var d = dayOf(from);
      !d.isAfter(last);
      d = DateTime(d.year, d.month, d.day + 1)) {
    DateTime at(int minutes) =>
        DateTime(d.year, d.month, d.day, 0, minutes);
    final stats = calc.statsFor(d);
    if (stats.sessions.isNotEmpty) {
      skipped.add((d, 'schon erfasst'));
      continue;
    }
    if (onlyWorkdays) {
      if (d.isBefore(calc.data.settings.startDate)) {
        skipped.add((d, 'vor Erfassungsbeginn'));
        continue;
      }
      final absence = stats.absence;
      if (absence != null) {
        skipped.add((d, absence.label));
        continue;
      }
      if (stats.target <= Duration.zero) {
        skipped.add((d, 'frei'));
        continue;
      }
    }
    if (at(times.to).isAfter(calc.now)) {
      skipped.add((d, 'liegt in der Zukunft'));
      continue;
    }
    final project = calc.data.dayProjectId(d);
    WorkSession session(int a, int b) =>
        WorkSession(id: id(), start: at(a), end: at(b), projectId: project);
    days.add(d);
    if (times.hasBreak) {
      sessions
        ..add(session(times.from, times.breakFrom!))
        ..add(session(times.breakTo!, times.to));
    } else {
      sessions.add(session(times.from, times.to));
    }
  }
  return BulkPlan(days, skipped, sessions);
}

/// Kurze Zusammenfassung ausgelassener Tage: je Grund die Anzahl, z. B.
/// „4 frei, 2 schon erfasst“.
String summarizeSkipped(List<(DateTime, String)> skipped) {
  final counts = <String, int>{};
  for (final (_, reason) in skipped) {
    counts[reason] = (counts[reason] ?? 0) + 1;
  }
  return counts.entries.map((e) => '${e.value} ${e.key}').join(', ');
}

/// „Mo., 07.12.“ – Tag ohne Jahr, für die Liste der Tage.
String formatBulkDay(DateTime d) {
  final full = formatDate(d);
  // „Mo., 07.12.2026“ ohne die Jahreszahl.
  return full.length > 4 ? full.substring(0, full.length - 4) : full;
}
