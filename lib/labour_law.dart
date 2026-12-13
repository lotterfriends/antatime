import 'balance.dart';
import 'format.dart';
import 'models.dart';

/// Höchstarbeitszeit am Tag (§ 3 ArbZG: 8 Stunden, verlängerbar auf 10).
const maxWorkPerDay = Duration(hours: 10);

/// Mindestruhezeit nach Ende der täglichen Arbeitszeit (§ 5 ArbZG).
const minRestPeriod = Duration(hours: 11);

/// Kürzere Unterbrechungen zählen nicht als Ruhepause (§ 4 ArbZG).
const minLegalBreak = Duration(minutes: 15);

/// Pflichtpause bei [worked] Arbeitszeit (§ 4 ArbZG): 30 Minuten bei mehr
/// als 6, 45 Minuten bei mehr als 9 Stunden.
Duration requiredBreak(Duration worked) => worked > const Duration(hours: 9)
    ? const Duration(minutes: 45)
    : worked > const Duration(hours: 6)
        ? const Duration(minutes: 30)
        : Duration.zero;

/// Pausen nach § 4 ArbZG: Lücken von mindestens [minLegalBreak] zwischen den
/// (nach Beginn sortierten) [sessions].
Duration legalBreaksOf(List<WorkSession> sessions) {
  var total = Duration.zero;
  for (var i = 1; i < sessions.length; i++) {
    final prevEnd = sessions[i - 1].end;
    if (prevEnd == null) continue;
    final gap = sessions[i].start.difference(prevEnd);
    if (gap >= minLegalBreak) total += gap;
  }
  return total;
}

/// Wie viel Arbeitszeit als Pause abzuziehen ist, damit [worked] (ohne
/// Pausen) zusammen mit den genommenen [breaks] § 4 ArbZG erfüllt.
///
/// Abgezogen wird nur so viel wie nötig: Wer 6:10 h ohne Pause arbeitet,
/// kommt auf 6:00 h (10 Minuten Pause genügen, denn mehr als 6 Stunden sind
/// es dann nicht mehr) – nicht auf 5:40 h.
Duration legalBreakDeduction(Duration worked, Duration breaks) {
  bool ok(Duration d) => breaks + d >= requiredBreak(worked - d);
  // Die Lösung liegt an einer Stufe: entweder ist die Pause dann lang genug
  // oder die Arbeitszeit fällt auf eine Schwelle.
  final candidates = [
    Duration.zero,
    const Duration(minutes: 30) - breaks,
    const Duration(minutes: 45) - breaks,
    worked - const Duration(hours: 6),
    worked - const Duration(hours: 9),
  ].where((d) => !d.isNegative && d <= worked).toList()
    ..sort();
  for (final d in candidates) {
    if (ok(d)) return d;
  }
  return Duration.zero;
}

/// Arbeitszeit ohne Pausenabzug, ab der nach Abzug ([legalBreakDeduction])
/// [net] erreicht ist – z. B. für den Zeitpunkt, zu dem die Tagesstunden
/// erreicht sind.
Duration grossForNet(Duration net, Duration breaks) {
  final missing = requiredBreak(net) - breaks;
  return missing.isNegative ? net : net + missing;
}

/// Was geprüft wird.
enum LabourLawCheck { maxDay, rest, breaks }

/// Ein Hinweis nach dem Arbeitszeitgesetz an einem Tag.
class LabourLawHint {
  const LabourLawHint(this.check, this.title, this.detail);

  final LabourLawCheck check;
  final String title;
  final String detail;
}

/// Ende der letzten Arbeitszeit vor dem ersten Beginn am [day] – also der
/// letzte Feierabend – und dieser Beginn. `null`, wenn am [day] keine
/// Arbeitszeit beginnt oder vorher nichts erfasst ist.
(DateTime, DateTime)? restBefore(AppData data, DateTime day) {
  final d = dayOf(day);
  DateTime? first;
  for (final s in data.sessions) {
    if (dayOf(s.start) == d && (first == null || s.start.isBefore(first))) {
      first = s.start;
    }
  }
  if (first == null) return null;
  DateTime? last;
  for (final s in data.sessions) {
    final end = s.end;
    // Nur Arbeitszeiten, die an einem früheren Tag begonnen haben: Lücken am
    // selben Tag sind Pausen.
    if (end == null || end.isAfter(first) || !dayOf(s.start).isBefore(d)) {
      continue;
    }
    if (last == null || end.isAfter(last)) last = end;
  }
  return last == null ? null : (last, first);
}

/// Hinweise nach dem Arbeitszeitgesetz für den [day] (leer, wenn
/// ausgeschaltet). Für heute gilt der Stand von jetzt.
///
/// Wurde am [day] Pause abgezogen (die Einstellung galt damals, siehe
/// [Settings.periods]), wird das immer erklärt – auch wenn die Hinweise
/// inzwischen ausgeschaltet sind.
List<LabourLawHint> labourLawHints(BalanceCalculator calc, DateTime day) {
  final s = calc.settings;
  final stats = calc.statsFor(day);
  final hints = <LabourLawHint>[];

  if (s.checksMaxDay && stats.worked > maxWorkPerDay) {
    hints.add(LabourLawHint(
      LabourLawCheck.maxDay,
      'Mehr als 10 Stunden gearbeitet',
      '${formatDuration(stats.worked)} h – erlaubt sind höchstens 10 Stunden '
          'am Tag (§ 3 ArbZG).',
    ));
  }

  if (s.checksRest) {
    final rest = restBefore(calc.data, day);
    if (rest != null) {
      final (end, start) = rest;
      final gap = start.difference(end);
      if (gap < minRestPeriod) {
        hints.add(LabourLawHint(
          LabourLawCheck.rest,
          'Ruhezeit unter 11 Stunden',
          'Nur ${formatDuration(gap)} h zwischen Feierabend '
              '(${formatDateShort(end)}, ${formatTime(end)} Uhr) und Beginn '
              'um ${formatTime(start)} Uhr – vorgeschrieben sind mindestens '
              '11 Stunden (§ 5 ArbZG).',
        ));
      }
    }
  }

  final deducted = stats.breakDeduction;
  if (s.checksBreaks || deducted > Duration.zero) {
    final required = requiredBreak(stats.grossWorked);
    final missing = required - stats.legalBreaks;
    if (missing > Duration.zero) {
      hints.add(LabourLawHint(
        LabourLawCheck.breaks,
        deducted > Duration.zero
            ? '${deducted.inMinutes} min Pause abgezogen'
            : 'Pause fehlt',
        'Bei mehr als ${required.inMinutes == 45 ? 9 : 6} Stunden Arbeit sind '
            '${required.inMinutes} Minuten Pause vorgeschrieben (§ 4 ArbZG, '
            'je mindestens 15 Minuten), genommen: '
            '${stats.legalBreaks.inMinutes} Minuten.'
            '${deducted > Duration.zero ? ' Die fehlende Pause wird von der Arbeitszeit abgezogen.' : ''}',
      ));
    }
  }
  return hints;
}
