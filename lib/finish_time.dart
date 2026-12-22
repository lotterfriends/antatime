import 'auto_break.dart';
import 'balance.dart';
import 'labour_law.dart';
import 'models.dart';

/// Voraussichtlicher Feierabend heute, wenn das Guthaben des Stundenkontos
/// dafür aufgebraucht wird (siehe [finishPreview]).
class FinishPreview {
  const FinishPreview({
    required this.start,
    required this.now,
    required this.at,
    required this.regular,
    required this.started,
    required this.running,
    required this.left,
  });

  /// Beginn der Arbeit heute – ohne Arbeitszeit [now].
  final DateTime start;
  final DateTime now;

  /// Feierabend mit angewendetem Guthaben; [now], wenn es schon reicht.
  final DateTime at;

  /// Feierabend ohne Guthaben; `null`, wenn das Soll schon erreicht ist.
  final DateTime? regular;

  /// Wurde heute schon gearbeitet?
  final bool started;

  /// Läuft die Arbeitszeit? Sonst gelten [at] und [regular] nur, wenn es
  /// jetzt (weiter) losgeht.
  final bool running;

  /// Guthaben, das nach dem Feierabend übrig bleibt; `null`, wenn es für
  /// heute noch nicht reicht.
  final Duration? left;

  /// Reicht das Guthaben schon jetzt für den Rest des Tages?
  bool get reached => left != null;
}

/// Wann ist heute Feierabend, wenn das Guthaben [applied] ganz aufgebraucht
/// wird und die Arbeitszeit ab jetzt ohne weitere Pause läuft? Die
/// automatische Pause ([Settings.autoBreak]) und ein Pausenabzug
/// ([Settings.deductsLegalBreaks]) sind berücksichtigt.
///
/// `null`, wenn es nichts anzuwenden gibt, heute frei ist (auch
/// Überstundenabbau: Der Tag ist dann schon abgezogen) oder die Zeit heute
/// nicht mehr reicht.
FinishPreview? finishPreview(BalanceCalculator calc, Duration applied) {
  final now = calc.now;
  final stats = calc.statsFor(now);
  if (applied <= Duration.zero ||
      !stats.isWorkday ||
      stats.absence != null ||
      stats.day.isBefore(calc.settings.startDate)) {
    return null;
  }
  final done = stats.worked >= stats.target;
  final goal = stats.target - applied;
  final reached = stats.worked >= goal;
  final at = reached ? now : _reachedAt(calc, stats, goal);
  if (at.isAfter(stats.dayEnd)) return null;
  return FinishPreview(
    start: stats.firstStart ?? now,
    now: now,
    at: at,
    regular: done ? null : _reachedAt(calc, stats, stats.target),
    started: stats.sessions.isNotEmpty,
    running: calc.data.running != null,
    // Überstunden von heute stecken schon in [applied].
    left: !reached
        ? null
        : done
            ? applied
            : stats.worked - goal,
  );
}

/// Zeitpunkt, zu dem heute [net] Arbeitszeit erreicht ist, wenn sie ab jetzt
/// läuft.
DateTime _reachedAt(BalanceCalculator calc, DayStats stats, Duration net) {
  final now = calc.now;
  final s = calc.settings;
  final deducts = calc.settingsFor(now).deductsLegalBreaks;
  final lastEnd = stats.lastEnd;

  DateTime after(DateTime from, Duration breaks) {
    final rest =
        (deducts ? grossForNet(net, breaks) : net) - stats.grossWorked;
    return rest.isNegative ? from : from.add(rest);
  }

  var breaks = legalBreaksOf(stats.sessions);
  if (s.autoBreak && s.autoBreakLength > 0) {
    final length = Duration(minutes: s.autoBreakLength);
    final (from, until) = autoBreakWindow(s, now);
    // Gerade automatisch pausiert: Weiter geht es am Ende der Pause.
    if (lastEnd == from && now.isBefore(until)) {
      return after(until, breaks + length);
    }
    // Die laufende Pause zählt mit, sobald es weitergeht.
    breaks += _openBreak(lastEnd, now);
    if (now.isBefore(from)) {
      final before = after(now, breaks);
      // Feierabend noch vor der Pause – sonst kommt sie dazu.
      return before.isAfter(from)
          ? after(now, breaks + length).add(length)
          : before;
    }
    return after(now, breaks);
  }
  return after(now, breaks + _openBreak(lastEnd, now));
}

/// Pause seit [lastEnd], soweit sie nach § 4 ArbZG zählt.
Duration _openBreak(DateTime? lastEnd, DateTime now) {
  if (lastEnd == null) return Duration.zero;
  final gap = now.difference(lastEnd);
  return gap >= minLegalBreak ? gap : Duration.zero;
}
