/// Schlägt Urlaubstage für ein Jahr vor.
///
/// Grundlage sind die freien Tage, die es ohnehin gibt (Wochenenden bzw.
/// freie Wochentage, Feiertage, schon eingetragener Urlaub). Krankheit und
/// andere Abwesenheiten zählen nicht als frei, bleiben aber unberührt. Dazwischen
/// liegen „Lücken“ aus Arbeitstagen; wer eine Lücke ganz mit Urlaub füllt,
/// verbindet die freien Tage davor und danach. Bewertet wird, wie viele Tage
/// am Stück je Urlaubstag frei werden – ein Brückentag nach Christi
/// Himmelfahrt bringt vier freie Tage für einen Urlaubstag. Urlaub in
/// Schulferien und Schließzeiten zählt auf Wunsch doppelt.
///
/// Das ist eine Faustregel, kein Beweis des Optimums: Die Vorschläge werden
/// der Reihe nach von der besten Bewertung abwärts genommen, bis die
/// Urlaubstage aufgebraucht sind.
library;

import 'balance.dart';
import 'models.dart';
import 'vacation_account.dart';

/// Ein Vorschlag: [from]–[to] ist die ganze freie Zeit samt Wochenenden und
/// Feiertagen, [ranges] sind die einzutragenden Urlaube.
///
/// Der lohnendste Teil eines Urlaubs (z. B. der Brückentag) steht für sich;
/// was ihn verlängert, folgt als eigener Vorschlag mit [extension] – dort
/// reicht [from]–[to] über den ganzen Urlaub samt der Teile davor, während
/// [vacationDays] und [ranges] nur die zusätzlichen Tage nennen.
class VacationSuggestion {
  VacationSuggestion({
    required this.from,
    required this.to,
    required this.ranges,
    required this.vacationDays,
    required this.reasons,
    this.extension = false,
  });

  /// Verlängert den Vorschlag davor in der Liste.
  final bool extension;

  final DateTime from;
  final DateTime to;

  /// Einzutragende Zeiträume – mehrere, wenn ein anderer Vorschlag
  /// dazwischen liegt. Vorhandene Abwesenheiten berühren sie nie.
  final List<({DateTime from, DateTime to})> ranges;

  /// Verbrauchte Urlaubstage (halbe Feiertage zählen halb).
  final double vacationDays;

  /// Feiertage und Ferien, die den Vorschlag begründen.
  final List<String> reasons;

  /// Freie Tage am Stück.
  int get freeDays => _daysBetween(from, to) + 1;
}

class VacationPlan {
  VacationPlan(this.suggestions, this.budget, this.freeDays);

  /// Nach Datum; Verlängerungen stehen direkt hinter ihrem Urlaub.
  final List<VacationSuggestion> suggestions;
  final double budget;

  /// Freie Tage aller Urlaube zusammen, wenn alles eingetragen wird.
  final int freeDays;

  double get used => suggestions.fold(0, (s, v) => s + v.vacationDays);
  double get unused => budget - used;
}

/// Fasst die Vorschläge je Urlaub zusammen: erst der Urlaub selbst, dahinter
/// seine Verlängerungen. Verbindet eine Verlängerung zwei Urlaube, gehören
/// beide dazu.
List<List<VacationSuggestion>> groupTrips(List<VacationSuggestion> suggestions) {
  final trips = <List<VacationSuggestion>>[];
  for (final s in suggestions) {
    if (!s.extension || trips.isEmpty) {
      trips.add([s]);
      continue;
    }
    // Reicht die Verlängerung bis in den Urlaub davor zurück?
    while (trips.length > 1 &&
        !trips[trips.length - 2].last.to.isBefore(s.from)) {
      final last = trips.removeLast();
      trips.last.addAll(last);
    }
    trips.last.add(s);
  }
  return trips;
}

DateTime _add(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

int _daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day)
        .difference(DateTime.utc(a.year, a.month, a.day))
        .inDays;

/// Im Jahr [year] bereits eingetragene Urlaubstage (Arbeitstage ohne
/// Feiertage, halbe Feiertage halb).
double plannedVacationDays(BalanceCalculator calc, int year) =>
    vacationDaysBetween(calc, DateTime(year), DateTime(year, 12, 31));

class _Candidate {
  _Candidate(this.first, this.last, this.score);
  final int first;
  final int last;
  final double score;
}

/// Verteilt bis zu [budget] Urlaubstage auf das Jahr [year].
///
/// Tage bis einschließlich [after] (z. B. heute) bleiben außen vor. Kein
/// Urlaub am Stück und kein Urlaub innerhalb derselben Ferien verbraucht
/// mehr als [maxBlock] Urlaubstage – schon eingetragener Urlaub zählt dabei
/// mit. Mit [preferClosures] zählen Tage in Schulferien und Schließzeiten
/// doppelt.
///
/// Dazu kommen bis zu [earlyBudget] Urlaubstage, die nur bis einschließlich
/// [earlyUntil] zu nehmen sind (z. B. ein Übertrag, der sonst verfällt); sie
/// werden für Tage bis dahin zuerst verbraucht.
VacationPlan suggestVacation(
  BalanceCalculator calc, {
  required int year,
  required double budget,
  DateTime? after,
  double maxBlock = 10,
  bool preferClosures = true,
  double earlyBudget = 0,
  DateTime? earlyUntil,
}) {
  if (earlyUntil == null) earlyBudget = 0;
  // Zwei Wochen Rand, damit freie Tage über den Jahreswechsel mitzählen.
  const margin = 14;
  final start = _add(DateTime(year), -margin);
  final n = _daysBetween(start, DateTime(year, 12, 31)) + 1 + margin;
  final days = [for (var i = 0; i < n; i++) _add(start, i)];

  // Urlaubstage, die der Tag kostet: 0 = ohnehin frei.
  final cost = List<double>.filled(n, 0);
  // Urlaubstage, die schon eingetragener Urlaub an dem Tag verbraucht.
  final booked = List<double>.filled(n, 0);
  final closure = List<bool>.filled(n, false);
  final choosable = List<bool>.filled(n, false);
  for (var i = 0; i < n; i++) {
    final d = days[i];
    final workday = calc.settingsFor(d).workdays.contains(d.weekday);
    choosable[i] = d.year == year && (after == null || d.isAfter(after));
    if (workday && calc.holidayFor(d) == null) {
      final value = calc.halfHolidayFor(d) != null ? 0.5 : 1.0;
      final absence =
          calc.data.absences.where((a) => a.covers(d)).firstOrNull;
      if (absence == null) {
        cost[i] = value;
      } else if (absence.type == AbsenceType.vacation) {
        booked[i] = value;
      } else if (absence.isOvertime) {
        // Überstundenabbau: schon frei, kostet keinen Urlaub – aber auch
        // nicht durch Urlaub zu ersetzen.
        choosable[i] = false;
      } else {
        // Krank o. Ä.: weder frei noch als Urlaub zu nehmen.
        cost[i] = value;
        choosable[i] = false;
      }
    }
    closure[i] = preferClosures && calc.closuresFor(d).isNotEmpty;
  }
  bool free(int i) => cost[i] == 0;

  // Zusammenhängende Ferien: je Tag die Nummer des Ferienzeitraums.
  final group = List<int>.filled(n, -1);
  var groups = 0;
  for (var i = 0; i < n; i++) {
    if (!closure[i]) continue;
    group[i] = i > 0 && closure[i - 1] ? group[i - 1] : groups++;
  }

  int freeBefore(int i) {
    var k = 0;
    while (i - 1 - k >= 0 && free(i - 1 - k)) {
      k++;
    }
    return k;
  }

  int freeAfter(int i) {
    var k = 0;
    while (i + 1 + k < n && free(i + 1 + k)) {
      k++;
    }
    return k;
  }

  double costOf(int first, int last) {
    var c = 0.0;
    for (var i = first; i <= last; i++) {
      c += cost[i];
    }
    return c;
  }

  // Nur Feiertage an Arbeitstagen schenken einen freien Tag – einer am
  // Wochenende macht die Woche davor nicht zur Brücke.
  bool holidayIn(int first, int last) {
    for (var i = first; i <= last; i++) {
      if (i < 0 || i >= n) continue;
      final d = days[i];
      if (!calc.settingsFor(d).workdays.contains(d.weekday)) continue;
      if (calc.holidayFor(d) != null || calc.halfHolidayFor(d) != null) {
        return true;
      }
    }
    return false;
  }

  final candidates = <_Candidate>[];
  for (var i = 0; i < n; i++) {
    if (free(i)) continue;
    // Lücke i..j aus Arbeitstagen.
    var j = i;
    while (j + 1 < n && !free(j + 1)) {
      j++;
    }
    final before = freeBefore(i), after_ = freeAfter(j);
    // Jeder wählbare Teil a..b der Lücke – meist die ganze; kürzer, wenn
    // Tage davon vergangen sind, im Nachbarjahr liegen oder belegt sind.
    for (var a = i; a <= j; a++) {
      if (!choosable[a]) continue;
      var b = a;
      while (b + 1 <= j && choosable[b + 1]) {
        b++;
      }
      // Freie Tage, an die der Teil anschließt.
      final lead = a == i ? before : 0, trail = b == j ? after_ : 0;
      var closureCost = 0.0;
      for (var k = a; k <= b; k++) {
        if (closure[k]) closureCost += cost[k];
      }
      final partCost = costOf(a, b);
      var whole = false;
      if (lead + trail > 0 && partCost <= maxBlock) {
        // Lohnt sich als Brücke an einem Feiertag oder in Ferien.
        if (closureCost > 0 || holidayIn(a - lead, b + trail)) {
          final stretch = lead + (b - a + 1) + trail;
          candidates.add(_Candidate(
              a, b, stretch / partCost * (1 + closureCost / partCost)));
          whole = true;
        }
      }
      // Nur die Tage, die in Ferien liegen (z. B. Schließzeit von Mittwoch
      // bis Freitag).
      for (var k = a; k <= b; k++) {
        if (!closure[k]) continue;
        var l = k;
        while (l + 1 <= b && closure[l + 1]) {
          l++;
        }
        if (k != a || l != b || !whole) {
          final segCost = costOf(k, l);
          if (segCost <= maxBlock) {
            final stretch =
                (l - k + 1) + (k == a ? lead : 0) + (l == b ? trail : 0);
            candidates.add(_Candidate(k, l, stretch / segCost * 2));
          }
        }
        k = l;
      }
      a = b;
    }
    i = j;
  }
  candidates.sort((a, b) {
    final c = b.score.compareTo(a.score);
    return c != 0 ? c : a.first.compareTo(b.first);
  });

  // Je Tag die Nummer des Vorschlags, der ihn gewählt hat (-1 = keiner).
  final piece = List<int>.filled(n, -1);
  bool chosen(int i) => piece[i] >= 0;
  final groupCost = List<double>.filled(groups, 0);
  for (var i = 0; i < n; i++) {
    if (group[i] >= 0) groupCost[group[i]] += booked[i];
  }
  final suggestions = <(int, int, VacationSuggestion)>[];
  var left = budget, earlyLeft = earlyBudget;
  for (final c in candidates) {
    var add = 0.0, early = 0.0;
    final perGroup = <int, double>{};
    for (var i = c.first; i <= c.last; i++) {
      if (chosen(i)) continue;
      add += cost[i];
      if (earlyUntil != null && !days[i].isAfter(earlyUntil)) early += cost[i];
      if (group[i] >= 0) {
        perGroup[group[i]] = (perGroup[group[i]] ?? 0) + cost[i];
      }
    }
    // Tage bis [earlyUntil] zuerst aus dem frühen Budget.
    final fromEarly = early < earlyLeft ? early : earlyLeft;
    if (add == 0 || add - fromEarly > left) continue;
    if (perGroup.entries.any((e) => groupCost[e.key] + e.value > maxBlock)) {
      continue;
    }
    // Der ganze Urlaub, zu dem der Vorschlag dann gehört.
    var first = c.first, last = c.last;
    while (first > 0 && (free(first - 1) || chosen(first - 1))) {
      first--;
    }
    while (last + 1 < n && (free(last + 1) || chosen(last + 1))) {
      last++;
    }
    // Urlaubstage darin: andere Vorschläge und schon eingetragener Urlaub.
    var others = 0.0, existing = 0.0;
    for (var i = first; i <= last; i++) {
      if (chosen(i)) others += cost[i];
      existing += booked[i];
    }
    if (add + others + existing > maxBlock) continue;

    final id = suggestions.length;
    final ranges = <({DateTime from, DateTime to})>[];
    final reasons = <String>[], closures = <String>[];
    int? rangeStart, rangeEnd;
    void flush() {
      if (rangeStart != null) {
        ranges.add((from: days[rangeStart!], to: days[rangeEnd!]));
      }
      rangeStart = rangeEnd = null;
    }

    for (var k = c.first; k <= c.last; k++) {
      if (chosen(k)) {
        // Anderer Vorschlag: nicht überdecken.
        flush();
      } else {
        piece[k] = id;
        rangeStart ??= k;
        rangeEnd = k;
        for (final cl in calc.closuresFor(days[k])) {
          if (!closures.contains(cl.label)) closures.add(cl.label);
        }
      }
    }
    flush();
    // Feiertage in den freien Tagen direkt um den Vorschlag.
    var lo = c.first, hi = c.last;
    while (lo > 0 && free(lo - 1)) {
      lo--;
    }
    while (hi + 1 < n && free(hi + 1)) {
      hi++;
    }
    for (var k = lo; k <= hi; k++) {
      final holiday =
          calc.holidayFor(days[k]) ?? calc.halfHolidayFor(days[k]);
      if (holiday != null && !reasons.contains(holiday.label)) {
        reasons.add(holiday.label);
      }
    }
    for (final e in perGroup.entries) {
      groupCost[e.key] += e.value;
    }
    earlyLeft -= fromEarly;
    left -= add - fromEarly;
    suggestions.add((
      c.first,
      id,
      VacationSuggestion(
        from: days[first],
        to: days[last],
        ranges: ranges,
        vacationDays: add,
        reasons: [...reasons, ...closures.where((x) => !reasons.contains(x))],
        extension: others > 0,
      ),
    ));
  }

  // Zusammenhängende Urlaube: freie Tage zählen und die Vorschläge je Urlaub
  // beieinander halten (in der Reihenfolge, in der sie gewählt wurden).
  var freeDays = 0;
  final blockOf = <int, int>{};
  for (var i = 0; i < n; i++) {
    if (!chosen(i)) continue;
    var first = i, last = i;
    while (first > 0 && free(first - 1)) {
      first--;
    }
    while (last + 1 < n && (free(last + 1) || chosen(last + 1))) {
      last++;
    }
    freeDays += last - first + 1;
    for (var k = i; k <= last; k++) {
      if (chosen(k)) blockOf[piece[k]] = first;
    }
    i = last;
  }
  suggestions.sort((a, b) {
    final c = blockOf[a.$2]!.compareTo(blockOf[b.$2]!);
    return c != 0 ? c : a.$2.compareTo(b.$2);
  });
  return VacationPlan(
      [for (final s in suggestions) s.$3], budget + earlyBudget, freeDays);
}
