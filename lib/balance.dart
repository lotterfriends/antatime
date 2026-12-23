import 'auto_break.dart';
import 'holidays.dart';
import 'labour_law.dart';
import 'models.dart';
import 'school_holidays.dart';

class DayStats {
  DayStats({
    required this.day,
    required this.sessions,
    required this.worked,
    required this.target,
    required this.absence,
    this.halfHoliday,
    this.absenceWorkFactor = 1,
    this.lateWorked = Duration.zero,
    this.lateWorkMinutes,
    this.lateWorkFactor = 1,
    this.stackWorkFactors = false,
    Duration? grossWorked,
    this.legalBreaks = Duration.zero,
  }) : grossWorked = grossWorked ?? worked;

  final DateTime day;

  /// Arbeitszeiten, die (auch nur teilweise) an diesem Tag liegen – über
  /// Mitternacht laufende also an beiden Tagen. Gezählt wird nur der Teil
  /// des Tages (siehe [worked], [startOf], [endOf]).
  final List<WorkSession> sessions;

  /// Arbeitszeit des Tages – nach Abzug fehlender Pause ([breakDeduction]).
  final Duration worked;

  /// Arbeitszeit, wie erfasst (ohne Pausenabzug).
  final Duration grossWorked;

  /// Pausen nach § 4 ArbZG (je mindestens 15 Minuten), heute samt der noch
  /// anstehenden automatischen Pause (siehe [BalanceCalculator.statsFor]).
  final Duration legalBreaks;

  /// Von der Arbeitszeit abgezogene fehlende Pause (siehe
  /// [Settings.deductsLegalBreaks]).
  Duration get breakDeduction => grossWorked - worked;

  /// Tagesbeginn und -ende (Mitternacht, lokal).
  DateTime get dayStart => day;
  DateTime get dayEnd => DateTime(day.year, day.month, day.day + 1);

  /// Beginn von [s] an diesem Tag (frühestens Mitternacht).
  DateTime startOf(WorkSession s) =>
      s.start.isBefore(dayStart) ? dayStart : s.start;

  /// Ende von [s] an diesem Tag (spätestens Mitternacht, `null` = läuft
  /// heute noch).
  DateTime? endOf(WorkSession s) {
    final e = s.end;
    if (e == null) return null;
    return e.isAfter(dayEnd) ? dayEnd : e;
  }

  /// Wie [endOf], bei laufender Arbeitszeit aber [now] – an einem früheren
  /// Tag Mitternacht, denn der Rest gehört schon zum nächsten Tag.
  DateTime endAt(WorkSession s, DateTime now) =>
      endOf(s) ?? (now.isAfter(dayEnd) ? dayEnd : now);

  /// Erster Beginn und letztes Ende des Tages (`null` = keine Arbeitszeit
  /// bzw. läuft noch).
  DateTime? get firstStart => sessions.isEmpty ? null : startOf(sessions.first);
  DateTime? get lastEnd => sessions.isEmpty ? null : endOf(sessions.last);

  /// Soll-Zeit des Tages (0 an freien Tagen).
  final Duration target;

  /// Abwesenheit an diesem Tag (Krank/Urlaub/…), falls vorhanden.
  final Absence? absence;

  /// Halber Feiertag an diesem Tag (Soll ist dann bereits halbiert).
  final Absence? halfHoliday;

  /// Faktor für Arbeit an Abwesenheitstagen (Einstellung).
  final double absenceWorkFactor;

  /// Arbeitszeit nach [lateWorkMinutes] (ohne Pausen).
  final Duration lateWorked;

  /// Uhrzeit (Minuten nach Mitternacht), ab der der Spätarbeits-Faktor gilt
  /// (`null` = aus).
  final int? lateWorkMinutes;

  /// Faktor für Arbeit nach [lateWorkMinutes] (Einstellung).
  final double lateWorkFactor;

  /// Zuschläge beider Faktoren addieren statt nur den höheren zu nehmen.
  final bool stackWorkFactors;

  /// Faktor, mit dem die Arbeitszeit dieses Tages ins Konto eingeht, weil
  /// eigentlich frei ist: an Feiertagen, im Urlaub, bei anderer Abwesenheit
  /// und an Tagen, die keine Arbeitstage sind (z. B. am Wochenende), der
  /// eingestellte Faktor – sonst (auch bei Krankheit an einem Arbeitstag) 1.
  /// Beim Überstundenabbau zählt Arbeit an einem Arbeitstag normal (1).
  double get absenceFactor => !isWorkday || _factorAbsence
      ? absenceWorkFactor
      : 1;

  /// Gilt der Abwesenheits-Faktor wegen der Abwesenheit (nicht wegen des
  /// freien Tages)? Nicht bei Krankheit und Überstundenabbau.
  bool get _factorAbsence =>
      absence != null &&
      absence!.type != AbsenceType.sick &&
      !absence!.isOvertime;

  /// Wofür [absenceFactor] gilt: die Abwesenheit oder der freie Tag.
  String get absenceFactorLabel =>
      _factorAbsence ? absence!.label : 'freier Tag';

  /// Faktor für die Arbeit nach [lateWorkMinutes] (1 = aus).
  double get lateFactor => lateWorkMinutes == null ? 1 : lateWorkFactor;

  /// Zuschlag durch den Abwesenheits-Faktor (0 bei Faktor 1).
  /// Pausen sind keine Arbeitszeit und bekommen keinen Zuschlag.
  Duration get absenceBonus => Duration(
      microseconds: (worked.inMicroseconds * (absenceFactor - 1)).round());

  /// Zuschlag durch den Spätarbeits-Faktor (0 bei Faktor 1). Gilt an dem
  /// Tag auch ein Abwesenheits-Faktor, addieren sich die Zuschläge nur bei
  /// [stackWorkFactors]; sonst zählt die Abendarbeit mit dem höheren Faktor
  /// (der Abend-Zuschlag ist dann nur der Teil über dem Abwesenheits-Faktor).
  Duration get lateBonus {
    final extra = stackWorkFactors
        ? lateFactor - 1
        : (lateFactor > absenceFactor ? lateFactor : absenceFactor) -
            absenceFactor;
    return Duration(
        microseconds: (lateWorked.inMicroseconds * extra).round());
  }

  /// Zählt Arbeit um [now] als spät? Ab [lateWorkMinutes] – und nach
  /// Mitternacht, solange eine Arbeitszeit vom Vortag noch läuft.
  bool lateAt(DateTime now) {
    final minutes = lateWorkMinutes;
    if (minutes == null) return false;
    return now.hour * 60 + now.minute >= minutes ||
        sessions.any((s) => s.end == null && s.start.isBefore(dayStart));
  }

  /// Faktor, mit dem Arbeit um [now] ins Konto eingeht (1 = kein Faktor
  /// aktiv) – zusammengesetzt wie in [bonus].
  double factorAt(DateTime now) {
    if (!lateAt(now)) return absenceFactor;
    if (stackWorkFactors) return absenceFactor + lateFactor - 1;
    return lateFactor > absenceFactor ? lateFactor : absenceFactor;
  }

  /// Zusätzlich gutgeschriebene Zeit durch die Faktoren.
  Duration get bonus => absenceBonus + lateBonus;

  bool get isWorkday => target > Duration.zero;

  /// Gutgeschriebene Zeit durch Abwesenheit: Abwesenheit an einem Arbeitstag
  /// zählt wie ein voll gearbeiteter Tag – außer beim Überstundenabbau, dort
  /// bleibt das Soll stehen und geht vom Stundenkonto ab.
  Duration get credited =>
      absence != null && isWorkday && !absence!.isOvertime
          ? target
          : Duration.zero;

  /// Überstundenabbau an einem Arbeitstag: das Soll, das vom Konto abgeht.
  Duration get overtimeTaken =>
      absence != null && absence!.isOvertime && isWorkday
          ? target
          : Duration.zero;

  /// Differenz zum Soll: positiv = Überstunden, negativ = Minusstunden.
  /// Arbeit an Abwesenheitstagen zählt voll (mal Faktor) als Überstunden,
  /// da das Soll bereits durch die Gutschrift erfüllt ist.
  Duration get diff => worked + bonus + credited - target;

  /// Was der Tag zählt, solange er noch läuft: Minusstunden erst nach
  /// Tagesende – beim Überstundenabbau aber schon ab Tagesbeginn, der Tag
  /// ist ja geplant frei.
  Duration get diffSoFar =>
      diff > Duration.zero || absence?.isOvertime == true
          ? diff
          : Duration.zero;

  /// Pausen = Lücken zwischen zwei Arbeitszeiten am selben Tag
  /// (kürzer als [minBreak] zählen nicht).
  Duration get breaks {
    var total = Duration.zero;
    for (var i = 1; i < sessions.length; i++) {
      final prevEnd = sessions[i - 1].end;
      if (prevEnd == null) continue;
      final gap = sessions[i].start.difference(prevEnd);
      if (gap >= minBreak) total += gap;
    }
    return total;
  }
}

/// Soll, Ist und Gutschrift (Feiertage, Abwesenheiten) eines Zeitraums.
typedef PeriodStats = ({Duration target, Duration worked, Duration credited});

/// Berechnet Tageswerte und das Stundenkonto.
class BalanceCalculator {
  BalanceCalculator(this.data, this.now) {
    // Über Mitternacht laufende Arbeitszeiten gehören zu jedem Tag, den sie
    // berühren; gezählt wird je Tag nur der Anteil (siehe [statsFor]).
    for (final s in data.sessions) {
      final end = s.end ?? now;
      var d = dayOf(s.start);
      final last = end.isAfter(s.start)
          ? dayOf(end.subtract(const Duration(microseconds: 1)))
          : d;
      for (var i = 0; !d.isAfter(last) && i < 400; i++) {
        _byDay.putIfAbsent(dayKey(d), () => []).add(s);
        d = DateTime(d.year, d.month, d.day + 1);
      }
    }
    for (final list in _byDay.values) {
      list.sort((a, b) => a.start.compareTo(b.start));
    }
  }

  final AppData data;
  final DateTime now;
  final Map<String, List<WorkSession>> _byDay = {};
  /// Feiertage je Jahr und Einstellungs-Zeitraum (`'$year/$period'`).
  final Map<String, Map<String, Absence>> _holidaysByYear = {};
  final Map<String, Map<String, Absence>> _christmasByYear = {};
  final Map<int, Settings> _periodSettings = {};

  /// Aktuelle Einstellungen.
  Settings get settings => data.settings;

  /// Einstellungen, die am [day] galten (siehe [Settings.periods]).
  Settings settingsFor(DateTime day) =>
      _settingsOf(settings.periodIndexFor(day));

  Settings _settingsOf(int period) =>
      _periodSettings.putIfAbsent(period, () => settings.forPeriod(period));

  /// Zeiträume, die Tage im Jahr [year] betreffen (`-1` = aktuelle).
  Iterable<int> _periodsIn(int year) sync* {
    final periods = settings.periods;
    final first = DateTime(year), last = DateTime(year, 12, 31);
    for (var i = 0; i < periods.length; i++) {
      final from = i == 0 ? null : periods[i - 1].until;
      if (!periods[i].until.isBefore(first) &&
          (from == null || from.isBefore(last))) {
        yield i;
      }
    }
    if (periods.isEmpty || periods.last.until.isBefore(last)) yield -1;
  }

  /// Soll-Zeit des Tages; an halben Feiertagen die Hälfte.
  Duration targetFor(DateTime day) {
    final s = settingsFor(day);
    if (!s.workdays.contains(day.weekday)) return Duration.zero;
    final full = Duration(minutes: s.targetMinutesOn(day.weekday));
    return halfHolidayFor(day) != null ? full ~/ 2 : full;
  }

  /// Halbe Feiertage (Heiligabend/Silvester) des Jahres als (nicht
  /// gespeicherte) Abwesenheiten. Ist eingestellt, dass ein Tag ganz frei
  /// ist, zählt er stattdessen als ganzer Feiertag (siehe [holidaysIn]); ist
  /// er ein normaler Arbeitstag, fehlt er ganz.
  List<Absence> halfHolidaysIn(int year) => _inYear(year, _halfHolidayMap);

  /// Einträge der Jahres-Tabellen aller Zeiträume, jeweils nur für die Tage,
  /// an denen der Zeitraum galt.
  List<Absence> _inYear(
      int year, Map<String, Absence> Function(int year, int period) map) {
    final out = <Absence>[];
    for (final p in _periodsIn(year)) {
      for (final a in map(year, p).values) {
        if (settings.periodIndexFor(a.from) == p) out.add(a);
      }
    }
    return out..sort((a, b) => a.from.compareTo(b.from));
  }

  Map<String, Absence> _halfHolidayMap(int year, int period) => {
        for (final e in _christmasMap(year, period).entries)
          if (e.value.half) e.key: e.value,
      };

  /// Heiligabend und Silvester – halb oder ganz frei je nach Einstellung;
  /// normale Arbeitstage fehlen.
  Map<String, Absence> _christmasMap(int year, int period) {
    final s = _settingsOf(period);
    return _christmasByYear.putIfAbsent('$year/$period', () => {
          for (final h in halfHolidaysFor(year))
            if (s.dayOffOn(h.date) case final off? when off != DayOff.none)
              dayKey(h.date): Absence(
                id: 'christmas-${dayKey(h.date)}',
                type: AbsenceType.holiday,
                from: h.date,
                to: h.date,
                note: h.name,
                half: off == DayOff.half,
              ),
        });
  }

  /// Halber Feiertag am [day], falls vorhanden.
  Absence? halfHolidayFor(DateTime day) =>
      _halfHolidayMap(day.year, settings.periodIndexFor(day))[dayKey(day)];

  /// Arbeitstage, die [a] belegt: halbe Feiertage zählen halb, ganze
  /// Feiertage gar nicht (außer [a] ist selbst ein Feiertag).
  double workdaysOf(Absence a) {
    var n = 0.0;
    for (var d = a.from;
        !d.isAfter(a.to);
        d = DateTime(d.year, d.month, d.day + 1)) {
      if (!settingsFor(d).workdays.contains(d.weekday)) continue;
      if (a.isHoliday) {
        n += a.half ? 0.5 : 1;
      } else if (holidayFor(d) == null) {
        n += halfHolidayFor(d) != null ? 0.5 : 1;
      }
    }
    return n;
  }

  /// Soll-Stunden, die [a] als Überstundenabbau vom Stundenkonto abzieht:
  /// das Soll der Arbeitstage ab Erfassungsbeginn ohne ganze Feiertage (an
  /// halben Feiertagen das halbe Soll) – wie in [DayStats.overtimeTaken].
  Duration overtimeOf(Absence a) {
    var total = Duration.zero;
    for (var d = a.from;
        !d.isAfter(a.to);
        d = DateTime(d.year, d.month, d.day + 1)) {
      if (d.isBefore(settings.startDate) || holidayFor(d) != null) continue;
      total += targetFor(d);
    }
    return total;
  }

  /// Ganze Feiertage des Jahres als (nicht gespeicherte) Abwesenheiten:
  /// gesetzliche Feiertage im gewählten Bundesland sowie Heiligabend und
  /// Silvester, sofern ganz frei.
  List<Absence> holidaysIn(int year) => _inYear(year, _holidayMap);

  Map<String, Absence> _holidayMap(int year, int period) {
    final s = _settingsOf(period);
    final state = s.federalState;
    return _holidaysByYear.putIfAbsent('$year/$period', () => {
          if (state != null)
            for (final h in holidaysFor(state, year))
              dayKey(h.date): Absence(
                id: 'holiday-${dayKey(h.date)}',
                type: AbsenceType.holiday,
                from: h.date,
                to: h.date,
                note: h.name,
              ),
          for (final e in _christmasMap(year, period).entries)
            if (!e.value.half) e.key: e.value,
        });
  }

  Absence? holidayFor(DateTime day) =>
      _holidayMap(day.year, settings.periodIndexFor(day))[dayKey(day)];

  /// Abwesenheit des Tages; ein Feiertag hat Vorrang (z. B. im Urlaub).
  Absence? absenceFor(DateTime day) {
    final holiday = holidayFor(day);
    if (holiday != null) return holiday;
    for (final a in data.absences) {
      if (a.covers(day)) return a;
    }
    return null;
  }

  /// Schulferien und Schließzeiten am [day] – nur zur Anzeige im Kalender;
  /// für das Stundenkonto zählen sie nicht (siehe [absenceFor]).
  List<Absence> closuresFor(DateTime day) => [
        for (final a in data.closures)
          if (a.covers(day)) a,
        for (final a in _schoolHolidays)
          if (a.covers(day)) a,
      ];

  /// Schulferien des gewählten Bundeslands ([Settings.schoolHolidayState])
  /// als nicht gespeicherte Ferien – aus der mitgelieferten Tabelle.
  late final List<Absence> _schoolHolidays = [
    for (final h in schoolHolidaysFor(settings.schoolHolidayState))
      Absence(
        id: '$schoolHolidayIdPrefix${dayKey(h.from)}',
        type: AbsenceType.closure,
        from: h.from,
        to: h.to,
        note: h.name,
      ),
  ];

  /// Schulferien, die Tage im Jahr [year] haben (siehe [closuresFor]).
  List<Absence> schoolHolidaysIn(int year) => [
        for (final a in _schoolHolidays)
          if (a.from.year <= year && a.to.year >= year) a,
      ];

  List<WorkSession> sessionsFor(DateTime day) =>
      List.unmodifiable(_byDay[dayKey(day)] ?? const <WorkSession>[]);

  DayStats statsFor(DateTime day) {
    final d = dayOf(day);
    final sessions = sessionsFor(d);
    final dayEnd = DateTime(d.year, d.month, d.day + 1);
    final gross = sessions.fold(
        Duration.zero, (sum, s) => sum + _overlap(s, d, dayEnd));
    final settings = settingsFor(d);
    final legalBreaks = legalBreaksOf(sessions) + _plannedAutoBreak(d);
    final worked = settings.deductsLegalBreaks
        ? gross - legalBreakDeduction(gross, legalBreaks)
        : gross;
    return DayStats(
      day: d,
      sessions: sessions,
      worked: worked,
      grossWorked: gross,
      legalBreaks: legalBreaks,
      target: targetFor(d),
      absence: absenceFor(d),
      halfHoliday: halfHolidayFor(d),
      absenceWorkFactor: settings.absenceWorkFactor,
      lateWorked: _lateWorked(d, sessions),
      lateWorkMinutes: settings.lateWorkMinutes,
      lateWorkFactor: settings.lateWorkFactor,
      stackWorkFactors: settings.stackWorkFactors,
    );
  }

  /// Heute noch anstehende automatische Pause ([Settings.autoBreak]): Sie
  /// zählt schon als genommen – sonst würde z. B. nach 6 Stunden Arbeit bis
  /// zur Mittagspause Pause abgezogen und die Pause damit doppelt. Ist sie
  /// vorbei, ist sie eine echte Lücke zwischen den Arbeitszeiten.
  ///
  /// Die automatische Pause gilt nur auf diesem Gerät: Ein anderes Gerät
  /// ohne sie kann bis zur Pause heute schon abziehen. Das betrifft nur den
  /// laufenden Tag – sobald die Pause gemacht ist, rechnen alle gleich.
  Duration _plannedAutoBreak(DateTime day) {
    final s = settings;
    if (!s.autoBreak || s.autoBreakLength < 1 || day != dayOf(now)) {
      return Duration.zero;
    }
    final (from, until) = autoBreakWindow(s, now);
    if (!now.isBefore(until)) return Duration.zero;
    final sessions = sessionsFor(day);
    if (sessions.isEmpty) return Duration.zero;
    final last = sessions.last;
    final end = last.end;
    final pending = end == null
        // Läuft seit vor der Pause: Sie kommt noch.
        ? now.isBefore(from) && last.start.isBefore(from)
        // Gerade automatisch pausiert.
        : end == from;
    return pending ? Duration(minutes: s.autoBreakLength) : Duration.zero;
  }

  /// Soll und Ist der Woche (Montag bis Sonntag) von [day]: [target] ist die
  /// Summe der Tages-Soll-Zeiten (die Wochenstunden), [worked] die
  /// Arbeitszeit der ganzen Woche und [credited] die Gutschrift für
  /// Feiertage und Abwesenheiten. Tage vor dem Erfassungsbeginn haben kein
  /// Soll.
  PeriodStats weekStatsFor(DateTime day) => _periodStats(
      DateTime(day.year, day.month, day.day - (day.weekday - 1)), 7);

  /// Soll und Ist des Kalendermonats von [day] – wie [weekStatsFor].
  PeriodStats monthStatsFor(DateTime day) => _periodStats(
      DateTime(day.year, day.month),
      DateTime(day.year, day.month + 1, 0).day);

  /// Soll und Ist des Tages von [day] – wie [weekStatsFor].
  PeriodStats dayStatsFor(DateTime day) => _periodStats(dayOf(day), 1);

  PeriodStats _periodStats(DateTime first, int days) {
    var target = Duration.zero;
    var worked = Duration.zero;
    var credited = Duration.zero;
    for (var i = 0; i < days; i++) {
      final stats = statsFor(DateTime(first.year, first.month, first.day + i));
      worked += stats.worked;
      if (stats.day.isBefore(settings.startDate)) continue;
      target += stats.target;
      credited += stats.credited;
    }
    return (target: target, worked: worked, credited: credited);
  }

  /// Anteil von [s] im Zeitraum [from] bis [to].
  Duration _overlap(WorkSession s, DateTime from, DateTime to) {
    final start = s.start.isAfter(from) ? s.start : from;
    final e = s.end ?? now;
    final end = e.isBefore(to) ? e : to;
    return end.isAfter(start) ? end.difference(start) : Duration.zero;
  }

  /// Arbeitszeit des Tages nach der eingestellten Uhrzeit. Läuft eine
  /// Arbeitszeit über Mitternacht weiter, zählt am Folgetag auch die Zeit ab
  /// Mitternacht als spät (Nachtarbeit).
  Duration _lateWorked(DateTime day, List<WorkSession> sessions) {
    final minutes = settingsFor(day).lateWorkMinutes;
    if (minutes == null) return Duration.zero;
    final dayEnd = DateTime(day.year, day.month, day.day + 1);
    final from = DateTime(day.year, day.month, day.day, 0, minutes);
    var total = Duration.zero;
    for (final s in sessions) {
      total += _overlap(s, s.start.isBefore(day) ? day : from, dayEnd);
    }
    return total;
  }

  /// Stundenkonto inkl. Startwert.
  ///
  /// Vergangene Tage zählen vollständig (nicht erfasste Arbeitstage gehen mit
  /// den Tagesstunden ins Minus). Der heutige Tag zählt erst nach Tagesende
  /// negativ – Überstunden von heute werden aber sofort gutgeschrieben.
  Duration balance() => balanceBefore(dayOf(now)) + balanceToday();

  /// Startwert plus alle Tage vor [day].
  Duration balanceBefore(DateTime day) {
    var total = Duration(minutes: settings.startBalanceMinutes);
    var d = settings.startDate;
    while (d.isBefore(day)) {
      total += statsFor(d).diff;
      d = DateTime(d.year, d.month, d.day + 1);
    }
    return total;
  }

  /// Beitrag des heutigen Tages: nur Überstunden, Minus erst nach Tagesende
  /// (außer beim Überstundenabbau, siehe [DayStats.diffSoFar]).
  Duration balanceToday() {
    final today = dayOf(now);
    if (settings.startDate.isAfter(today)) return Duration.zero;
    return statsFor(today).diffSoFar;
  }

  /// Summe der Differenzen für den Zeitraum [from] bis [to] (inklusive),
  /// begrenzt auf Tage ab dem Erfassungsbeginn und bis heute.
  Duration diffBetween(DateTime from, DateTime to) {
    var total = Duration.zero;
    final today = dayOf(now);
    var d = dayOf(from).isBefore(settings.startDate)
        ? settings.startDate
        : dayOf(from);
    final last = dayOf(to).isAfter(today) ? today : dayOf(to);
    while (!d.isAfter(last)) {
      final stats = statsFor(d);
      total += d == today ? stats.diffSoFar : stats.diff;
      d = DateTime(d.year, d.month, d.day + 1);
    }
    return total;
  }
}
