import 'balance.dart';
import 'format.dart';
import 'labour_law.dart';
import 'models.dart';

/// Ab diesem Anteil des Stundenbudgets (in Prozent) gilt es als fast
/// verbraucht: Dann weist die App darauf hin (siehe [budgetWarningAt]).
const budgetWarnPercent = 90;

/// Verbrauchter Anteil, ab dem gewarnt wird.
Duration budgetWarnLevel(Duration budget) => budget * budgetWarnPercent ~/ 100;

/// Stundenbudget eines Projekts und was davon verbraucht ist.
class BudgetStatus {
  const BudgetStatus({required this.budget, required this.used});

  final Duration budget;
  final Duration used;

  Duration get remaining => budget - used;
  bool get exceeded => used > budget;

  /// Fast (oder ganz) verbraucht.
  bool get near => used >= budgetWarnLevel(budget);

  /// Verbrauchter Anteil von 0 bis 1.
  double get fraction =>
      (used.inMicroseconds / budget.inMicroseconds).clamp(0, 1).toDouble();

  /// Z. B. „32 von 40 Stunden verbraucht“.
  String get text =>
      '${formatBudgetHours(used)} von ${formatBudgetHours(budget)} Stunden '
      'verbraucht';

  /// Zusatz, sobald das Budget fast verbraucht ist – sonst `null`.
  String? get hint => exceeded
      ? 'Budget um ${formatDuration(-remaining)} h überschritten'
      : near
          ? 'Budget fast verbraucht – noch ${formatDuration(remaining)} h'
          : null;
}

/// Volle Stunden ohne Minuten („40“), sonst „37:30“.
String formatBudgetHours(Duration d) =>
    d.inMinutes % 60 == 0 ? '${d.inHours}' : formatDuration(d);

/// Gearbeitete Zeit je Projekt ([Project.id], `null` = Standardprojekt) über
/// alle Tage ab [from] bis vor [before]. Wie im Projektbericht um den
/// Pausenabzug des Tages anteilig gekürzt.
Map<String?, Duration> projectUsage(BalanceCalculator calc,
    {DateTime? from, DateTime? before}) {
  final days = <DateTime>{};
  for (final s in calc.data.sessions) {
    final end = s.end ?? calc.now;
    var d = dayOf(s.start);
    if (from != null && d.isBefore(from)) d = from;
    while (d.isBefore(end) && (before == null || d.isBefore(before))) {
      days.add(d);
      d = DateTime(d.year, d.month, d.day + 1);
    }
  }
  final out = <String?, Duration>{};
  for (final d in days) {
    final s = calc.statsFor(d);
    if (s.grossWorked <= Duration.zero) continue;
    final factor = s.worked.inMicroseconds / s.grossWorked.inMicroseconds;
    for (final x in s.sessions) {
      final t = (s.endOf(x) ?? calc.now).difference(s.startOf(x));
      if (t <= Duration.zero) continue;
      final net = Duration(microseconds: (t.inMicroseconds * factor).round());
      out.update(calc.data.projectById(x.projectId)?.id, (v) => v + net,
          ifAbsent: () => net);
    }
  }
  return out;
}

/// Stand des Budgets von Projekt [id] bei der gearbeiteten Zeit [usage]
/// (siehe [projectUsage]); `null` ohne Budget.
BudgetStatus? budgetStatus(
    AppData data, String? id, Map<String?, Duration> usage) {
  final budget = data.budgetOf(id);
  return budget == null
      ? null
      : BudgetStatus(budget: budget, used: usage[id] ?? Duration.zero);
}

/// Zeitpunkt, zu dem das Budget des laufenden Projekts fast verbraucht ist
/// ([budgetWarnPercent]), wenn die Arbeitszeit weiterläuft – `null`, wenn
/// keine läuft, das Projekt kein Budget hat oder es schon so weit ist.
DateTime? budgetWarningAt(
    BalanceCalculator calc, Map<String?, Duration> usage) {
  final running = calc.data.running;
  if (running == null) return null;
  final status = budgetStatus(calc.data, running.projectId, usage);
  if (status == null || status.near) return null;
  var remaining = budgetWarnLevel(status.budget) - status.used;
  // Mit Pausenabzug wächst die Arbeitszeit nicht gleichmäßig weiter.
  if (calc.settingsFor(calc.now).deductsLegalBreaks) {
    final today = calc.statsFor(calc.now);
    remaining = grossForNet(today.worked + remaining, today.legalBreaks) -
        today.grossWorked;
  }
  return calc.now.add(remaining);
}

/// Text der Benachrichtigung zu [budgetWarningAt] – mit dem Stand, der dann
/// erreicht ist. Die Android-Seite schreibt dasselbe (BudgetReminder.kt).
String budgetWarningText(AppData data, String? id) {
  final budget = data.budgetOf(id) ?? Duration.zero;
  final status = BudgetStatus(budget: budget, used: budgetWarnLevel(budget));
  return '„${data.projectName(id)}“: ${status.text}';
}

/// Budgets für die Android-Seite, die selbst plant (BudgetReminder.kt), je
/// Projekt in ms: `budget`, `warn` (ab da wird gewarnt) und `deducted` – der
/// bisherige Pausenabzug. Die native Seite zählt nur, was erfasst ist, und
/// zieht ihn davon ab.
Map<String, Map<String, int>> budgetReminders(
    BalanceCalculator calc, Map<String?, Duration> usage) {
  final data = calc.data;
  final out = <String, Map<String, int>>{};
  for (final p in data.projects) {
    final budget = data.budgetOf(p.id);
    if (budget == null) continue;
    var gross = Duration.zero;
    for (final s in data.sessions) {
      if (s.projectId != p.id) continue;
      final t = (s.end ?? calc.now).difference(s.start);
      if (t > Duration.zero) gross += t;
    }
    final deducted = gross - (usage[p.id] ?? Duration.zero);
    out[p.id] = {
      'budget': budget.inMilliseconds,
      'warn': budgetWarnLevel(budget).inMilliseconds,
      'deducted': deducted.inMilliseconds,
    };
  }
  return out;
}
