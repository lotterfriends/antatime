import 'dart:math';

import 'balance.dart';
import 'models.dart';

/// Urlaubstage von [from] bis [to] (jeweils einschließlich) mit dem, was sie
/// kosten: Arbeitstage ohne Feiertage, halbe Feiertage halb. Geht nur die
/// Tage eingetragener Urlaube durch, nicht jeden Tag des Zeitraums.
Iterable<(DateTime, double)> _vacationDays(
    BalanceCalculator calc, DateTime from, DateTime to) sync* {
  final first = dayOf(from), last = dayOf(to);
  final seen = <DateTime>{};
  for (final a in calc.data.absences) {
    if (a.type != AbsenceType.vacation) continue;
    if (a.to.isBefore(first) || a.from.isAfter(last)) continue;
    for (var d = a.from.isBefore(first) ? first : a.from;
        !d.isAfter(a.to) && !d.isAfter(last);
        d = DateTime(d.year, d.month, d.day + 1)) {
      // Wie [BalanceCalculator.absenceFor]: Feiertage gehen vor, bei
      // Überschneidungen zählt die Abwesenheit, die dort gilt.
      if (!seen.add(d)) continue;
      if (calc.absenceFor(d)?.type != AbsenceType.vacation) continue;
      if (!calc.settingsFor(d).workdays.contains(d.weekday)) continue;
      yield (d, calc.halfHolidayFor(d) != null ? 0.5 : 1.0);
    }
  }
}

/// Eingetragene Urlaubstage von [from] bis [to] (jeweils einschließlich):
/// Arbeitstage ohne Feiertage, halbe Feiertage halb.
double vacationDaysBetween(BalanceCalculator calc, DateTime from, DateTime to) =>
    _vacationDays(calc, from, to).fold(0.0, (n, e) => n + e.$2);

/// Urlaubskonto eines Jahres.
class VacationYear {
  const VacationYear({
    required this.year,
    required this.entitlement,
    required this.carryOver,
    required this.carryOverManual,
    required this.expiry,
    required this.forfeited,
    required this.taken,
    required this.planned,
    required this.today,
  });

  final int year;

  /// Anspruch im Jahr.
  final double entitlement;

  /// Übertrag aus dem Vorjahr (negativ = im Vorjahr zu viel genommen).
  final double carryOver;

  /// Von Hand festgelegt ([Settings.vacationCarryOver]) statt berechnet.
  final bool carryOverManual;

  /// Bis zu diesem Tag ist der Übertrag zu nehmen; `null` = verfällt nicht.
  final DateTime? expiry;

  /// Teil des Übertrags, der bis [expiry] nicht als Urlaub eingetragen ist –
  /// verfallen bzw. (vor dem Tag) verfällt, wenn nicht noch Urlaub davor
  /// eingetragen wird.
  final double forfeited;

  /// Bis einschließlich heute genommene Urlaubstage.
  final double taken;

  /// Nach heute eingetragene Urlaubstage.
  final double planned;

  final DateTime today;

  /// Noch nicht eingetragener Urlaub (ohne den verfallenden Übertrag) – zum
  /// Jahresende der Übertrag ins Folgejahr.
  double get rest => entitlement + carryOver - forfeited - taken - planned;

  /// Ist der Übertrag schon verfallen ([expiry] vorbei)?
  bool get expired => expiry != null && today.isAfter(expiry!);
}

/// Urlaubskonten der Jahre vom Erfassungsbeginn bis [year] zu [today]; leer,
/// wenn [year] vor dem Erfassungsbeginn liegt. Der Übertrag ist jeweils der
/// Rest des Vorjahrs, im ersten Jahr 0 – außer er ist von Hand festgelegt.
List<VacationYear> vacationAccounts(
    BalanceCalculator calc, int year, DateTime today) {
  final s = calc.settings;
  final day = dayOf(today);
  final out = <VacationYear>[];
  for (var y = s.startDate.year; y <= year; y++) {
    final manual = s.vacationCarryOver[y];
    final carry = manual ?? (out.isEmpty ? 0.0 : out.last.rest);
    final expiry = s.vacationExpiryIn(y);
    // Ein Durchlauf je Jahr: genommen, geplant, bis zum Verfallstag.
    var taken = 0.0, planned = 0.0, beforeExpiry = 0.0;
    for (final (d, v) in _vacationDays(calc, DateTime(y), DateTime(y, 12, 31))) {
      if (d.isAfter(day)) {
        planned += v;
      } else {
        taken += v;
      }
      if (expiry != null && !d.isAfter(expiry)) beforeExpiry += v;
    }
    final forfeited =
        expiry == null || carry <= 0 ? 0.0 : max(0.0, carry - beforeExpiry);
    out.add(VacationYear(
      year: y,
      entitlement: s.vacationDaysIn(y),
      carryOver: carry,
      carryOverManual: manual != null,
      expiry: expiry,
      forfeited: forfeited,
      taken: taken,
      planned: planned,
      today: day,
    ));
  }
  return out;
}

/// Urlaubskonto des Jahres [year] (`null` vor dem Erfassungsbeginn).
VacationYear? vacationAccount(BalanceCalculator calc, int year, DateTime today) =>
    vacationAccounts(calc, year, today).lastOrNull;
