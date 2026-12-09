import 'balance.dart';
import 'format.dart';
import 'models.dart';

/// CSV-Export der Arbeitszeiten für einen Zeitraum: eine Zeile je Tag und
/// eine Summenzeile. Trennzeichen Semikolon und Dezimalkomma, damit die
/// Datei in einer deutschen Tabellenkalkulation direkt richtig aufgeht.
/// Zeiten in Stunden als Dezimalzahl (z. B. 8,50), damit man damit rechnen
/// kann.
///
/// Wird auf Projekte gebucht ([Settings.projectBooking]), nennt eine weitere
/// Spalte je Tag die Stunden je Projekt, z. B. „Allgemein 6,50 | Kunde 1,50“.
///
/// Die Differenz zählt wie im Stundenkonto: nur ab dem Erfassungsbeginn und
/// bis heute, heute nur im Plus.
String exportCsv(AppData data, DateTime from, DateTime to, {DateTime? now}) {
  final calc = BalanceCalculator(data, now ?? DateTime.now());
  final today = dayOf(calc.now);
  final first = dayOf(from);
  final last = dayOf(to);
  final projects = data.settings.projectBooking;

  final rows = <List<String>>[
    [
      'Datum',
      'Wochentag',
      'Beginn',
      'Ende',
      'Arbeitszeit (h)',
      'Pausen (h)',
      'Soll (h)',
      'Zuschläge (h)',
      'Abwesenheit',
      'Differenz (h)',
      'Notizen',
      if (projects) 'Projekte (h)',
    ],
  ];

  var worked = Duration.zero;
  var breaks = Duration.zero;
  var target = Duration.zero;
  var bonus = Duration.zero;
  var diff = Duration.zero;

  for (var d = first;
      !d.isAfter(last);
      d = DateTime(d.year, d.month, d.day + 1)) {
    final s = calc.statsFor(d);
    final sessions = s.sessions;
    final firstStart = s.firstStart;
    final lastEnd = s.lastEnd;
    final absence = s.absence ?? s.halfHoliday;
    final counts = !d.isBefore(data.settings.startDate) && !d.isAfter(today);
    Duration? dayDiff;
    if (counts) {
      dayDiff = d == today && s.diff.isNegative ? Duration.zero : s.diff;
      diff += dayDiff;
    }
    worked += s.worked;
    breaks += s.breaks;
    target += s.target;
    bonus += s.bonus;

    rows.add([
      formatDateShort(d),
      weekdayShort[d.weekday - 1],
      firstStart == null ? '' : formatTime(firstStart),
      lastEnd == null ? '' : formatTime(lastEnd),
      _hours(s.worked),
      _hours(s.breaks),
      _hours(s.target),
      _hours(s.bonus),
      absence == null
          ? ''
          : _text(absence.half ? '${absence.label} (halb)' : absence.label),
      dayDiff == null ? '' : _hours(dayDiff),
      _text(sessions
          .map((x) => x.note?.trim() ?? '')
          .where((n) => n.isNotEmpty)
          .join(' | ')),
      if (projects) _text(_byProject(data, s, calc.now)),
    ]);
  }

  rows.add([
    'Summe',
    '',
    '',
    '',
    _hours(worked),
    _hours(breaks),
    _hours(target),
    _hours(bonus),
    '',
    _hours(diff),
    '',
    if (projects) '',
  ]);

  return '${rows.map((r) => r.map(_cell).join(';')).join('\r\n')}\r\n';
}

/// Arbeitszeit des Tages je Projekt, in der Reihenfolge der ersten Buchung.
String _byProject(AppData data, DayStats s, DateTime now) {
  final total = <String, Duration>{};
  for (final x in s.sessions) {
    final d = (s.endOf(x) ?? now).difference(s.startOf(x));
    if (d <= Duration.zero) continue;
    total.update(data.projectName(x.projectId), (v) => v + d,
        ifAbsent: () => d);
  }
  return total.entries.map((e) => '${e.key} ${_hours(e.value)}').join(' | ');
}

/// Stunden mit zwei Nachkommastellen und Dezimalkomma, z. B. „-1,25“.
String _hours(Duration d) {
  final s = (d.inSeconds / 3600).toStringAsFixed(2).replaceAll('.', ',');
  return s == '-0,00' ? '0,00' : s;
}

/// Freitext (Notizen): Beginnt er mit einem Zeichen, das Tabellen-
/// programme als Formel lesen (`=`, `+`, `-`, `@`, Tab, CR), wird ein `'`
/// vorangestellt – sonst würde z. B. `=HYPERLINK(…)` ausgeführt. Nicht für
/// die Stunden-Spalten, die legitim negativ sind.
String _text(String v) =>
    v.isNotEmpty && '=+-@\t\r'.contains(v[0]) ? "'$v" : v;

/// Zelle nach RFC 4180 in Anführungszeichen, falls nötig.
String _cell(String v) {
  if (!v.contains(RegExp(r'[;"\r\n]'))) return v;
  return '"${v.replaceAll('"', '""')}"';
}
