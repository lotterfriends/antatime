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

/// Durchschnitt der Tage mit Arbeitszeit. Heute bleibt außen vor – der Tag
/// ist noch nicht zu Ende und würde die Werte verzerren.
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
  /// `null`, wenn es keinen passenden Tag gibt. Arbeit über Mitternacht zählt
  /// zu dem Tag, an dem sie begann; ein Ende um 2 Uhr ist dabei 26 Uhr –
  /// [endMinutes] ist schon wieder in eine Uhrzeit umgerechnet.
  final int? startMinutes;
  final int? endMinutes;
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

  var days = 0, starts = 0, ends = 0, startSum = 0, endSum = 0;
  var avgWorked = Duration.zero, avgBreaks = Duration.zero;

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

      if (d == today || s.worked <= Duration.zero) continue;
      days++;
      avgWorked += s.worked;
      avgBreaks += s.breaks;
      // Vom Vortag weiterlaufende Arbeit ist weder Beginn noch Feierabend.
      final own = s.sessions.where((x) => !x.start.isBefore(d));
      if (own.isEmpty) continue;
      starts++;
      startSum += _minutesSince(d, own.first.start);
      final end = own.last.end;
      if (end == null) continue;
      ends++;
      endSum += _minutesSince(d, end);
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
    averages: days == 0
        ? null
        : YearAverages(
            days: days,
            worked: avgWorked ~/ days,
            breaks: avgBreaks ~/ days,
            startMinutes: starts == 0 ? null : (startSum / starts).round(),
            endMinutes:
                ends == 0 ? null : (endSum / ends).round() % (24 * 60),
          ),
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

void _addProjects(Map<String?, Duration> out, AppData data, DayStats s,
    DateTime now) {
  if (s.grossWorked <= Duration.zero) return;
  final factor = s.worked.inMicroseconds / s.grossWorked.inMicroseconds;
  for (final x in s.sessions) {
    final t = (s.endOf(x) ?? now).difference(s.startOf(x));
    if (t <= Duration.zero) continue;
    final net = Duration(microseconds: (t.inMicroseconds * factor).round());
    // Gelöschte Projekte zählen zum Standardprojekt.
    out.update(data.projectById(x.projectId)?.id, (v) => v + net,
        ifAbsent: () => net);
  }
}
