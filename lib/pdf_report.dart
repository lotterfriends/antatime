import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'balance.dart';
import 'format.dart';
import 'models.dart';

/// Ein Tag im Monatsbericht. Leere Werte (`null`) bleiben im PDF leer.
class MonthReportDay {
  MonthReportDay({
    required this.day,
    required this.start,
    required this.end,
    required this.worked,
    required this.breaks,
    required this.target,
    required this.bonus,
    required this.diff,
    required this.remark,
  });

  final DateTime day;
  final DateTime? start;
  final DateTime? end;
  final Duration worked;

  /// Zeit zwischen [start] und [end], die nicht als Arbeitszeit zählt:
  /// Lücken zwischen den Arbeitszeiten und die nach dem Arbeitszeitgesetz
  /// abgezogene Pause. So ergeben Beginn, Ende, Pause und Arbeitszeit
  /// zusammen ein stimmiges Bild.
  final Duration breaks;

  /// Soll des Tages; vor dem Erfassungsbeginn 0 (zählt nicht).
  final Duration target;
  final Duration bonus;

  /// Differenz wie im Stundenkonto; `null` vor dem Erfassungsbeginn und in
  /// der Zukunft.
  final Duration? diff;

  /// Abwesenheit bzw. Feiertag und Notizen, z. B. „Urlaub (halb) · Büro“.
  final String remark;

  /// Kein Soll (Wochenende, Feiertag, freier Tag, vor dem
  /// Erfassungsbeginn) – im PDF grau hinterlegt.
  bool get free => target == Duration.zero;
}

/// Inhalt des Monatsberichts, unabhängig vom PDF berechnet (testbar).
class MonthReport {
  MonthReport({
    required this.month,
    required this.today,
    required this.days,
    required this.balanceBefore,
    required this.absenceDays,
    required this.plannedAbsenceDays,
    required this.projects,
  });

  /// Erster Tag des Monats.
  final DateTime month;

  /// Tag, an dem der Bericht berechnet wurde.
  final DateTime today;
  final List<MonthReportDay> days;

  /// Stundenkonto zu Beginn des Monats (inkl. Startwert); `null`, wenn der
  /// Monat ganz vor dem Erfassungsbeginn liegt.
  final Duration? balanceBefore;

  /// Abwesenheiten an Arbeitstagen bis heute, z. B. {„Urlaub“: 2,5}.
  final Map<String, double> absenceDays;

  /// Abwesenheiten an Arbeitstagen nach heute (im laufenden Monat).
  final Map<String, double> plannedAbsenceDays;

  /// Arbeitszeit je Projekt (nur bei Buchung auf Projekte), in der
  /// Reihenfolge der ersten Buchung – wie die Arbeitszeit nach Abzug der
  /// gesetzlichen Pause, anteilig auf die Projekte des Tages verteilt.
  final Map<String, Duration> projects;

  DateTime get lastDay => DateTime(month.year, month.month + 1, 0);

  /// Der Monat ist vorbei (oder heute ist sein letzter Tag); sonst zeigt
  /// der Bericht einen Zwischenstand bis [today].
  bool get complete => !lastDay.isAfter(today);

  Duration _sum(Duration Function(MonthReportDay d) f,
          {bool untilToday = false}) =>
      days
          .where((d) => !untilToday || !d.day.isAfter(today))
          .fold(Duration.zero, (a, d) => a + f(d));

  Duration get worked => _sum((d) => d.worked);
  Duration get breaks => _sum((d) => d.breaks);
  Duration get target => _sum((d) => d.target);

  /// Soll bis heute – im laufenden Monat das Gegenstück zu [diff].
  Duration get targetSoFar => _sum((d) => d.target, untilToday: true);
  Duration get bonus => _sum((d) => d.bonus);
  Duration get diff => _sum((d) => d.diff ?? Duration.zero);

  Duration? get balanceAfter =>
      balanceBefore == null ? null : balanceBefore! + diff;
}

/// Berechnet den Monatsbericht für den Kalendermonat von [month]. Soll,
/// Differenz und Abwesenheiten zählen wie im Stundenkonto erst ab dem
/// Erfassungsbeginn; die Differenz nur bis heute, heute nur im Plus.
MonthReport buildMonthReport(AppData data, DateTime month, {DateTime? now}) {
  final calc = BalanceCalculator(data, now ?? DateTime.now());
  final today = dayOf(calc.now);
  final first = DateTime(month.year, month.month);
  final last = DateTime(month.year, month.month + 1, 0);
  final start = data.settings.startDate;

  final days = <MonthReportDay>[];
  final taken = <AbsenceType, double>{};
  final planned = <AbsenceType, double>{};
  final projects = <String, Duration>{};

  for (var d = first;
      !d.isAfter(last);
      d = DateTime(d.year, d.month, d.day + 1)) {
    final s = calc.statsFor(d);
    final tracked = !d.isBefore(start);
    final counts = tracked && !d.isAfter(today);

    final absence = s.absence ?? s.halfHoliday;
    if (s.absence case final a?
        when tracked && AbsenceType.editable.contains(a.type) && s.isWorkday) {
      (d.isAfter(today) ? planned : taken).update(
          a.type, (v) => v + (a.half ? .5 : 1),
          ifAbsent: () => a.half ? .5 : 1);
    }
    if (data.settings.projectBooking) _addProjects(data, s, calc.now, projects);

    final remark = [
      if (absence != null)
        absence.half ? '${absence.label} (halb)' : absence.label,
      for (final x in s.sessions)
        if (x.note?.trim() case final n? when n.isNotEmpty) n,
    ].join(' · ');

    final firstStart = s.firstStart, lastEnd = s.lastEnd;
    final span = firstStart != null && lastEnd != null
        ? lastEnd.difference(firstStart)
        : null;
    final breaks = span != null && span > s.worked
        ? span - s.worked
        : span == null
            ? s.breaks + s.breakDeduction
            : Duration.zero;

    days.add(MonthReportDay(
      day: d,
      start: firstStart,
      end: lastEnd,
      worked: s.worked,
      breaks: breaks,
      target: tracked ? s.target : Duration.zero,
      bonus: s.bonus,
      diff: counts ? (d == today ? s.diffSoFar : s.diff) : null,
      remark: remark,
    ));
  }

  Map<String, double> labelled(Map<AbsenceType, double> m) => {
        for (final t in AbsenceType.editable)
          if (m.containsKey(t)) t.label: m[t]!,
      };

  return MonthReport(
    month: first,
    today: today,
    days: days,
    balanceBefore: last.isBefore(start) ? null : calc.balanceBefore(first),
    absenceDays: labelled(taken),
    plannedAbsenceDays: labelled(planned),
    projects: projects,
  );
}

/// Arbeitszeit des Tages je Projekt: die erfassten Zeiten, um den
/// Pausenabzug des Tages anteilig gekürzt, damit die Summe der Projekte der
/// Arbeitszeit entspricht.
void _addProjects(
    AppData data, DayStats s, DateTime now, Map<String, Duration> into) {
  final gross = <String, Duration>{};
  for (final x in s.sessions) {
    final t = (s.endOf(x) ?? now).difference(s.startOf(x));
    if (t <= Duration.zero) continue;
    gross.update(data.projectName(x.projectId), (v) => v + t,
        ifAbsent: () => t);
  }
  final total = gross.values.fold(Duration.zero, (a, b) => a + b);
  if (total == Duration.zero) return;
  final factor = s.worked.inMicroseconds / total.inMicroseconds;
  for (final MapEntry(:key, :value) in gross.entries) {
    final net = Duration(microseconds: (value.inMicroseconds * factor).round());
    into.update(key, (v) => v + net, ifAbsent: () => net);
  }
}

/// Dateiname wie „antatime-monatsbericht-2026-11.pdf“.
String monthReportFileName(DateTime month) =>
    'antatime-monatsbericht-${month.year}-'
    '${month.month.toString().padLeft(2, '0')}.pdf';

/// Erzeugt das PDF (A4 hoch) zum Abgeben oder Unterschreiben: Kopf mit
/// Monat und optional [name], eine Zeile je Tag, Summen mit Stundenkonto
/// und Unterschriftsfelder für Arbeitnehmer und Arbeitgeber.
///
/// [regular] und [bold] müssen Unicode-Schriften sein (z. B. Noto Sans),
/// die eingebauten PDF-Schriften können keine „–“ oder „−“.
Future<Uint8List> renderMonthReport(
  MonthReport r, {
  required pw.Font regular,
  required pw.Font bold,
  String? name,
  DateTime? created,
}) {
  final createdAt = created ?? DateTime.now();
  final showBonus = r.bonus != Duration.zero;
  const grey = PdfColor.fromInt(0xFFF0F0F0);
  const line = PdfColor.fromInt(0xFFBDBDBD);
  const muted = PdfColor.fromInt(0xFF616161);
  final small = pw.TextStyle(fontSize: 8, color: muted);

  // Noto Sans hat kein „−“ (U+2212), das [formatDuration] für negative
  // Werte nutzt: im PDF ein einfaches Minus.
  String hm(Duration d) => formatDuration(d).replaceAll('−', '-');
  String signed(Duration d) => formatSigned(d).replaceAll('−', '-');
  final text = pdfTextCleaner(regular);
  String dur(Duration d) => d == Duration.zero ? '' : hm(d);

  const cellPadding = pw.EdgeInsets.symmetric(horizontal: 4, vertical: 1.6);

  /// Zahlen ([center]) stehen mittig unter ihrer Überschrift.
  pw.Widget cell(String text, {bool center = false, bool head = false}) =>
      pw.Padding(
        padding: cellPadding,
        child: pw.Text(text,
            textAlign: center ? pw.TextAlign.center : pw.TextAlign.left,
            style: head ? pw.TextStyle(font: bold, fontSize: 8) : null),
      );

  // Spalten: Tag, Datum, Beginn, Ende, Pause, Arbeitszeit, Soll, [Zuschläge],
  // Differenz, Bemerkung.
  final headers = [
    'Tag',
    'Datum',
    'Beginn',
    'Ende',
    'Pause',
    'Arbeitszeit',
    'Soll',
    if (showBonus) 'Zuschläge',
    'Differenz',
    'Bemerkung',
  ];
  final remarkCol = headers.length - 1;

  final table = pw.Table(
    border: const pw.TableBorder(
      bottom: pw.BorderSide(color: line, width: .5),
      horizontalInside: pw.BorderSide(color: line, width: .5),
    ),
    columnWidths: {
      for (var i = 0; i < remarkCol; i++) i: const pw.IntrinsicColumnWidth(),
      remarkCol: const pw.FlexColumnWidth(),
    },
    children: [
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(width: .8))),
        children: [
          for (var i = 0; i < headers.length; i++)
            cell(headers[i],
                head: true, center: i > 1 && i < remarkCol),
        ],
      ),
      for (final d in r.days)
        pw.TableRow(
          decoration: d.free ? const pw.BoxDecoration(color: grey) : null,
          children: [
            cell(weekdayShort[d.day.weekday - 1]),
            cell('${d.day.day.toString().padLeft(2, '0')}.'
                '${d.day.month.toString().padLeft(2, '0')}.'),
            cell(d.start == null ? '' : formatTime(d.start!), center: true),
            cell(d.end == null ? '' : formatTime(d.end!), center: true),
            cell(dur(d.breaks), center: true),
            cell(dur(d.worked), center: true),
            cell(dur(d.target), center: true),
            if (showBonus) cell(dur(d.bonus), center: true),
            cell(
                d.diff == null ||
                        (d.diff == Duration.zero && d.free && d.worked == Duration.zero)
                    ? ''
                    : signed(d.diff!),
                center: true),
            cell(text(d.remark)),
          ],
        ),
      pw.TableRow(
        decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(width: .8))),
        children: [
          // „Summe“ unter dem Datum, damit die Spalte „Tag“ schmal bleibt.
          cell(''),
          cell('Summe', head: true),
          cell(''),
          cell(''),
          cell(hm(r.breaks), center: true, head: true),
          cell(hm(r.worked), center: true, head: true),
          cell(hm(r.target), center: true, head: true),
          if (showBonus) cell(hm(r.bonus), center: true, head: true),
          cell(signed(r.diff), center: true, head: true),
          cell(''),
        ],
      ),
    ],
  );

  pw.TableRow sumRow(String label, String value, {bool strong = false}) =>
      pw.TableRow(children: [
        pw.Padding(
            padding: const pw.EdgeInsets.only(right: 16, bottom: 3),
            child: pw.Text(label,
                style: strong ? pw.TextStyle(font: bold) : null)),
        pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 3),
            child: pw.Text(value,
                textAlign: pw.TextAlign.right,
                style: strong ? pw.TextStyle(font: bold) : null)),
      ]);

  final today = _dm(r.today);
  final summary = pw.Table(
    defaultColumnWidth: const pw.IntrinsicColumnWidth(),
    tableWidth: pw.TableWidth.min,
    children: [
      sumRow('Arbeitszeit', '${hm(r.worked)} h'),
      if (showBonus) sumRow('Zuschläge', '${hm(r.bonus)} h'),
      if (r.complete)
        sumRow('Soll', '${hm(r.target)} h')
      else ...[
        sumRow('Soll im Monat', '${hm(r.target)} h'),
        sumRow('Soll bis $today', '${hm(r.targetSoFar)} h'),
      ],
      sumRow(r.complete ? 'Differenz im Monat' : 'Differenz bis $today',
          '${signed(r.diff)} h'),
      if (r.balanceBefore != null) ...[
        sumRow('Stundenkonto zum Monatsbeginn',
            '${signed(r.balanceBefore!)} h'),
        sumRow(
            r.complete
                ? 'Stundenkonto zum Monatsende'
                : 'Stundenkonto am $today',
            '${signed(r.balanceAfter!)} h',
            strong: true),
      ],
    ],
  );

  String days(Map<String, double> m) => m.entries
      .map((e) => '${e.key} ${formatHoursNumber(e.value)} '
          '${e.value == 1 ? 'Tag' : 'Tage'}')
      .join(', ');
  final extras = [
    if (r.absenceDays.isNotEmpty) 'Abwesenheiten: ${days(r.absenceDays)}',
    if (r.plannedAbsenceDays.isNotEmpty)
      'Geplant nach dem $today: ${days(r.plannedAbsenceDays)}',
    if (r.projects.isNotEmpty)
      'Projekte: ${r.projects.entries.map((e) => '${text(e.key)} '
          '${hm(e.value)} h').join(', ')}',
  ];

  pw.Widget signature(String label) => pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(height: 32),
            pw.Container(
                decoration: const pw.BoxDecoration(
                    border: pw.Border(top: pw.BorderSide(width: .6)))),
            pw.SizedBox(height: 3),
            pw.Text(label, style: small),
          ],
        ),
      );

  final doc = pw.Document(
    title: 'Arbeitszeitnachweis ${formatMonth(r.month)}',
    creator: 'AnTaTime',
    author: name == null ? null : text(name.trim()),
  );
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(40, 30, 40, 26),
    theme: pw.ThemeData.withFont(base: regular, bold: bold)
        .copyWith(defaultTextStyle: pw.TextStyle(font: regular, fontSize: 8.5)),
    footer: (c) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 8),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
              'Erstellt mit AnTaTime am ${formatDateShort(createdAt)} um '
              '${formatTime(createdAt)} · Zeiten in Stunden:Minuten',
              style: small),
          pw.Text('Seite ${c.pageNumber} von ${c.pagesCount}', style: small),
        ],
      ),
    ),
    build: (c) => [
      pw.Text('Arbeitszeitnachweis',
          style: pw.TextStyle(font: bold, fontSize: 16)),
      pw.SizedBox(height: 2),
      pw.Text(formatMonth(r.month), style: const pw.TextStyle(fontSize: 12)),
      pw.SizedBox(height: 8),
      if (name != null && name.trim().isNotEmpty)
        pw.Text('Name: ${text(name.trim())}'),
      pw.Text('Zeitraum: ${formatDateShort(r.month)} – '
          '${formatDateShort(r.lastDay)}'),
      if (!r.complete)
        pw.Text('Stand: ${formatDateShort(r.today)} (Monat noch nicht '
            'abgeschlossen)'),
      pw.SizedBox(height: 10),
      table,
      pw.SizedBox(height: 10),
      // Summen links, Abwesenheiten, Projekte und Hinweis daneben – so
      // passt ein Monat mit Unterschriften auf eine Seite.
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        summary,
        pw.SizedBox(width: 24),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              for (final e in extras) ...[
                pw.Text(e),
                pw.SizedBox(height: 3),
              ],
              pw.Text(
                  'Pause: Zeit zwischen Beginn und Ende, die nicht als '
                  'Arbeitszeit zählt, einschließlich gesetzlich abgezogener '
                  'Pause.',
                  style: small),
            ],
          ),
        ),
      ]),
      pw.SizedBox(height: 4),
      pw.Row(children: [
        signature('Datum, Unterschrift Arbeitnehmer/in'),
        pw.SizedBox(width: 32),
        signature('Datum, Unterschrift Arbeitgeber/in'),
      ]),
    ],
  ));
  return doc.save();
}

String _dm(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.';

/// Ersetzt Zeichen, die [font] nicht darstellen kann (z. B. Emojis), durch
/// „?“, statt sie im PDF stillschweigend wegzulassen. Zusammengesetzte
/// Zeichen (Emoji mit Hautfarbe, Familien …) werden zu einem „?“.
String Function(String) pdfTextCleaner(pw.Font font) {
  if (font is! pw.TtfFont) return (s) => s;
  final glyphs = TtfParser(font.data).charToGlyphIndexMap;
  return (s) {
    final out = StringBuffer();
    var replaced = false;
    for (final rune in s.runes) {
      // Variantenwähler und Verbinder (ZWJ) gehören zum Zeichen davor.
      if ((rune >= 0xFE00 && rune <= 0xFE0F) || rune == 0x200D) continue;
      if (glyphs.containsKey(rune) || rune == 0x0A) {
        out.writeCharCode(rune);
        replaced = false;
      } else if (rune == 0x2212) {
        out.write('-');
        replaced = false;
      } else if (!replaced) {
        out.write('?');
        replaced = true;
      }
    }
    return out.toString();
  };
}
