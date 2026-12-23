import 'balance.dart';
import 'models.dart';

/// Ein Monat der Jahresauswertung.
class YearMonth {
  YearMonth({
    required this.month,
    required this.worked,
    required this.diff,
    required this.balance,
  });

  /// Erster Tag des Monats.
  final DateTime month;
  final Duration worked;

  /// Saldo des Monats; `null`, solange die Erfassung noch nicht begonnen hat.
  final Duration? diff;

  /// Stundenkonto am Monatsende bzw. heute; `null` wie bei [diff].
  final Duration? balance;
}

/// Durchschnitt der Tage mit Arbeitszeit. Anders als im Stundenkonto zählt
/// Arbeit über Mitternacht hier ganz zu dem Tag, an dem sie begann – sonst
/// wären aus einer Nachtschicht zwei kurze Tage geworden. Heute und noch
/// laufende Arbeit bleiben außen vor, sie würden die Werte verzerren.
class YearAverages {
  YearAverages({
    required this.days,
    required this.worked,
    required this.breaks,
    required this.startMinutes,
    required this.endMinutes,
  });

  /// Zahl der Tage, aus denen der Durchschnitt berechnet ist (mindestens 1).
  final int days;
  final Duration worked;
  final Duration breaks;

  /// Durchschnittlicher Beginn und Feierabend in Minuten nach Mitternacht.
  final int startMinutes;
  final int endMinutes;
}

/// Inhalt der Jahresauswertung (Verlauf → Jahr), unabhängig von der Anzeige
/// berechnet.
class YearReport {
  YearReport({
    required this.year,
    required this.worked,
    required this.openingBalance,
    required this.firstDay,
    required this.balances,
    required this.months,
    required this.averages,
    required this.byProject,
  });

  final int year;

  /// Arbeitszeit des Jahres bis heute.
  final Duration worked;

  /// Stundenkonto vor [firstDay].
  final Duration openingBalance;

  /// Erster Tag des Jahres, der zum Stundenkonto zählt (1. Januar oder der
  /// Erfassungsbeginn).
  final DateTime firstDay;

  /// Stundenkonto am Ende jedes Tages ab [firstDay], höchstens bis heute.
  /// Leer, wenn die Erfassung erst später beginnt.
  final List<Duration> balances;

  /// Die Monate bis heute.
  final List<YearMonth> months;

  /// `null` ohne abgeschlossene Tage mit Arbeitszeit.
  final YearAverages? averages;

  /// Stunden je Projekt ([Project.id], `null` = Standardprojekt), das größte
  /// zuerst. Wie im Projektbericht um abgezogene Pause anteilig gekürzt.
  final List<({String? id, Duration worked})> byProject;

  Duration get closingBalance =>
      balances.isEmpty ? openingBalance : balances.last;
  Duration get diff => closingBalance - openingBalance;

  /// Tag zum Eintrag [i] von [balances].
  DateTime dayAt(int i) =>
      DateTime(firstDay.year, firstDay.month, firstDay.day + i);
}

/// Erstes Jahr, für das es etwas auszuwerten gibt.
int firstReportYear(AppData data) => data.sessions.fold(
    data.settings.startDate.year,
    (y, s) => s.start.year < y ? s.start.year : y);

YearReport buildYearReport(BalanceCalculator calc, int year) {
  final data = calc.data;
  final today = dayOf(calc.now);
  final startDate = calc.settings.startDate;
  final jan1 = DateTime(year);
  final firstDay = startDate.isAfter(jan1) ? startDate : jan1;
  final opening = calc.balanceBefore(firstDay);

  var balance = opening;
  var total = Duration.zero;
  final balances = <Duration>[];
  final months = <YearMonth>[];
  final projects = <String?, Duration>{};

  for (var m = 1; m <= 12; m++) {
    final month = DateTime(year, m);
    if (month.isAfter(today)) break;
    var worked = Duration.zero;
    var diff = Duration.zero;
    var counted = false;
    for (var d = month;
        d.month == m && !d.isAfter(today);
        d = DateTime(d.year, d.month, d.day + 1)) {
      final s = calc.statsFor(d);
      worked += s.worked;
      if (!d.isBefore(startDate)) {
        counted = true;
        final dayDiff = d == today ? s.diffSoFar : s.diff;
        diff += dayDiff;
        balance += dayDiff;
        balances.add(balance);
      }
      _addProjects(projects, data, s, calc.now);
    }
    total += worked;
    months.add(YearMonth(
      month: month,
      worked: worked,
      diff: counted ? diff : null,
      balance: counted ? balance : null,
    ));
  }

  return YearReport(
    year: year,
    worked: total,
    openingBalance: opening,
    firstDay: firstDay,
    balances: balances,
    months: months,
    averages: _averages(calc, year),
    byProject: [
      for (final e in projects.entries) (id: e.key, worked: e.value),
    ]..sort((a, b) => b.worked.compareTo(a.worked)),
  );
}

/// Uhrzeit von [t] in Minuten nach Mitternacht von [day] (am Folgetag über
/// 24 Stunden) – nach der Uhr, unabhängig von der Zeitumstellung.
int _minutesSince(DateTime day, DateTime t) =>
    DateTime.utc(t.year, t.month, t.day, t.hour, t.minute)
        .difference(DateTime.utc(day.year, day.month, day.day))
        .inMinutes;

/// Kürzere Unterbrechungen über Mitternacht gehören noch zur selben Schicht.
const _maxShiftGap = Duration(hours: 4);

/// Fasst die Arbeitszeiten zu Schichten zusammen, je Tag des Beginns eine.
/// Was nach Mitternacht weitergeht (nach einer Pause oder einem
/// Projektwechsel), gehört zur Schicht vom Vortag.
List<List<WorkSession>> _shifts(AppData data) {
  final sorted = [...data.sessions]..sort((a, b) => a.start.compareTo(b.start));
  final shifts = <List<WorkSession>>[];
  for (final s in sorted) {
    final shift = shifts.lastOrNull;
    if (shift != null) {
      final first = dayOf(shift.first.start);
      final day = dayOf(s.start);
      final end = shift.last.end;
      if (day == first ||
          day == DateTime(first.year, first.month, first.day + 1) &&
              end != null &&
              s.start.difference(end) < _maxShiftGap) {
        shift.add(s);
        continue;
      }
    }
    shifts.add([s]);
  }
  return shifts;
}

YearAverages? _averages(BalanceCalculator calc, int year) {
  final today = dayOf(calc.now);
  var days = 0, startSum = 0, endSum = 0;
  var worked = Duration.zero, breaks = Duration.zero;
  for (final shift in _shifts(calc.data)) {
    final day = dayOf(shift.first.start);
    if (day.year != year || !day.isBefore(today)) continue;
    if (shift.any((s) => s.isRunning)) continue;
    var net = Duration.zero, gaps = Duration.zero;
    var end = shift.first.start;
    for (final s in shift) {
      final gap = s.start.difference(end);
      if (gap >= minBreak) gaps += gap;
      if (s.end!.isAfter(end)) end = s.end!;
      for (var d = dayOf(s.start);
          d.isBefore(s.end!);
          d = DateTime(d.year, d.month, d.day + 1)) {
        net += _netOf(calc.statsFor(d), s, calc.now);
      }
    }
    if (net <= Duration.zero) continue;
    days++;
    worked += net;
    breaks += gaps;
    startSum += _minutesSince(day, shift.first.start);
    endSum += _minutesSince(day, end);
  }
  if (days == 0) return null;
  return YearAverages(
    days: days,
    worked: worked ~/ days,
    breaks: breaks ~/ days,
    startMinutes: (startSum / days).round(),
    endMinutes: (endSum / days).round() % (24 * 60),
  );
}

/// Arbeitszeit von [x] am Tag [s], anteilig um den Pausenabzug des Tages
/// gekürzt.
Duration _netOf(DayStats s, WorkSession x, DateTime now) {
  // Läuft [x] noch, endet der Anteil früherer Tage um Mitternacht.
  final end = s.endOf(x) ?? (now.isAfter(s.dayEnd) ? s.dayEnd : now);
  final t = end.difference(s.startOf(x));
  if (t <= Duration.zero || s.grossWorked <= Duration.zero) {
    return Duration.zero;
  }
  return Duration(
      microseconds: (t.inMicroseconds *
              (s.worked.inMicroseconds / s.grossWorked.inMicroseconds))
          .round());
}

void _addProjects(Map<String?, Duration> out, AppData data, DayStats s,
    DateTime now) {
  for (final x in s.sessions) {
    final net = _netOf(s, x, now);
    if (net <= Duration.zero) continue;
    // Gelöschte Projekte zählen zum Standardprojekt.
    out.update(data.projectById(x.projectId)?.id, (v) => v + net,
        ifAbsent: () => net);
  }
}
