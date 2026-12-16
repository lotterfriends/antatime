import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'balance.dart';
import 'format.dart';
import 'models.dart';
import 'pdf_report.dart' show pdfTextCleaner;

/// Wofür ein Projektbericht erstellt wird: alle Projekte, eine Gruppe oder
/// ein einzelnes Projekt.
class ProjectReportScope {
  /// Alle Projekte.
  const ProjectReportScope.all()
      : groupId = null,
        projectId = null,
        _single = false;

  /// Die Projekte der Gruppe [id].
  const ProjectReportScope.group(String id)
      : groupId = id,
        projectId = null,
        _single = false;

  /// Das Projekt [id]; `null` = Standardprojekt.
  const ProjectReportScope.project(String? id)
      : groupId = null,
        projectId = id,
        _single = true;

  final String? groupId;
  final String? projectId;
  final bool _single;

  bool get isAll => groupId == null && !_single;
  bool get isGroup => groupId != null;
  bool get isProject => _single;
}

/// Eine Arbeitszeit im Projektbericht (bei Arbeitszeiten über Mitternacht
/// der Teil des Tages).
class ProjectReportRow {
  ProjectReportRow({
    required this.start,
    required this.end,
    required this.duration,
    required this.project,
    required this.note,
  });

  final DateTime start;
  final DateTime end;

  /// Dauer nach anteiligem Abzug gesetzlich fehlender Pause (wie die
  /// Stunden je Projekt im Monatsbericht).
  final Duration duration;
  final String project;
  final String note;
}

/// Inhalt des Projektberichts, unabhängig vom PDF berechnet (testbar).
class ProjectReport {
  ProjectReport({
    required this.month,
    required this.today,
    required this.scope,
    required this.title,
    required this.rows,
    required this.byProject,
    required this.byGroup,
    required this.deducted,
  });

  /// Erster Tag des Monats.
  final DateTime month;

  /// Tag, an dem der Bericht berechnet wurde.
  final DateTime today;
  final ProjectReportScope scope;

  /// Wofür der Bericht gilt, z. B. „Projekt: Webshop“, „Gruppe: Kunde A“
  /// oder „Alle Projekte“.
  final String title;
  final List<ProjectReportRow> rows;

  /// Stunden je Projekt, in der Reihenfolge der ersten Buchung.
  final Map<String, Duration> byProject;

  /// Stunden je Gruppe (nur im Bericht über alle Projekte, wenn es Gruppen
  /// gibt); Projekte ohne Gruppe unter [noGroupLabel].
  final Map<String, Duration> byGroup;

  /// Wurde bei mindestens einer Arbeitszeit fehlende Pause abgezogen?
  final bool deducted;

  static const noGroupLabel = 'Ohne Gruppe';

  DateTime get lastDay => DateTime(month.year, month.month + 1, 0);
  bool get complete => !lastDay.isAfter(today);
  Duration get total =>
      rows.fold(Duration.zero, (a, r) => a + r.duration);
}

/// Berechnet den Projektbericht für den Kalendermonat von [month]: die
/// Arbeitszeiten, die auf die Projekte von [scope] gebucht sind. Die Dauer
/// ist wie im Monatsbericht um den Pausenabzug des Tages anteilig gekürzt –
/// die Summen beider Berichte passen so zusammen.
ProjectReport buildProjectReport(
    AppData data, DateTime month, ProjectReportScope scope,
    {DateTime? now}) {
  final calc = BalanceCalculator(data, now ?? DateTime.now());
  final first = DateTime(month.year, month.month);
  final last = DateTime(month.year, month.month + 1, 0);
  final group =
      data.groups.where((g) => g.id == scope.groupId).firstOrNull;
  final only = data.projectById(scope.projectId)?.id;

  bool matches(String? projectId) => scope.isAll
      ? true
      : scope.isGroup
          ? group != null && data.groupOf(projectId)?.id == group.id
          : data.projectById(projectId)?.id == only;

  final rows = <ProjectReportRow>[];
  final byProject = <String, Duration>{};
  final byGroup = <String, Duration>{};
  final grouped = scope.isAll && data.groups.isNotEmpty;
  var deducted = false;

  for (var d = first;
      !d.isAfter(last);
      d = DateTime(d.year, d.month, d.day + 1)) {
    final s = calc.statsFor(d);
    Duration length(WorkSession x) =>
        (s.endOf(x) ?? calc.now).difference(s.startOf(x));
    final gross = s.sessions
        .map(length)
        .where((t) => t > Duration.zero)
        .fold(Duration.zero, (a, b) => a + b);
    if (gross == Duration.zero) continue;
    final factor = s.worked.inMicroseconds / gross.inMicroseconds;
    for (final x in s.sessions) {
      final t = length(x);
      if (t <= Duration.zero || !matches(x.projectId)) continue;
      final net = Duration(microseconds: (t.inMicroseconds * factor).round());
      if (net < t) deducted = true;
      final name = data.projectName(x.projectId);
      rows.add(ProjectReportRow(
        start: s.startOf(x),
        end: s.endOf(x) ?? calc.now,
        duration: net,
        project: name,
        note: x.note?.trim() ?? '',
      ));
      byProject.update(name, (v) => v + net, ifAbsent: () => net);
      if (grouped) {
        byGroup.update(
            data.groupOf(x.projectId)?.name ?? ProjectReport.noGroupLabel,
            (v) => v + net,
            ifAbsent: () => net);
      }
    }
  }
  rows.sort((a, b) => a.start.compareTo(b.start));

  return ProjectReport(
    month: first,
    today: dayOf(calc.now),
    scope: scope,
    title: scope.isAll
        ? 'Alle Projekte'
        : scope.isGroup
            ? 'Gruppe: ${group?.name ?? '–'}'
            : 'Projekt: ${data.projectName(only)}',
    rows: rows,
    byProject: byProject,
    byGroup: byGroup,
    deducted: deducted,
  );
}

/// Dateiname wie „antatime-projektbericht-2026-11-kunde-a.pdf“.
String projectReportFileName(ProjectReport r) {
  final slug = r.scope.isAll
      ? ''
      : r.title
          .substring(r.title.indexOf(':') + 1)
          .toLowerCase()
          .replaceAll('ä', 'ae')
          .replaceAll('ö', 'oe')
          .replaceAll('ü', 'ue')
          .replaceAll('ß', 'ss')
          .replaceAll(RegExp('[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-+|-+$'), '');
  return 'antatime-projektbericht-${r.month.year}-'
      '${r.month.month.toString().padLeft(2, '0')}'
      '${slug.isEmpty ? '' : '-$slug'}.pdf';
}

/// Erzeugt das PDF (A4 hoch): Kopf mit Monat, Projekt bzw. Gruppe und
/// optional [name], eine Zeile je Arbeitszeit mit Notiz, darunter die Summe
/// und – bei mehreren Projekten – die Stunden je Projekt und je Gruppe.
///
/// [regular] und [bold] müssen Unicode-Schriften sein (siehe
/// `renderMonthReport`).
Future<Uint8List> renderProjectReport(
  ProjectReport r, {
  required pw.Font regular,
  required pw.Font bold,
  String? name,
  DateTime? created,
}) {
  final createdAt = created ?? DateTime.now();
  const line = PdfColor.fromInt(0xFFBDBDBD);
  const muted = PdfColor.fromInt(0xFF616161);
  final small = pw.TextStyle(fontSize: 8, color: muted);
  String hm(Duration d) => formatDuration(d).replaceAll('−', '-');
  final text = pdfTextCleaner(regular);
  // Die Spalte „Projekt“ nur, wenn mehrere vorkommen können.
  final showProject = !r.scope.isProject;

  pw.Widget cell(String text, {bool center = false, bool head = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 1.8),
        child: pw.Text(text,
            textAlign: center ? pw.TextAlign.center : pw.TextAlign.left,
            style: head ? pw.TextStyle(font: bold, fontSize: 8) : null),
      );

  final headers = [
    'Tag',
    'Datum',
    'Beginn',
    'Ende',
    'Dauer',
    if (showProject) 'Projekt',
    'Notiz',
  ];
  final noteCol = headers.length - 1;

  final table = pw.Table(
    border: const pw.TableBorder(
      bottom: pw.BorderSide(color: line, width: .5),
      horizontalInside: pw.BorderSide(color: line, width: .5),
    ),
    columnWidths: {
      for (var i = 0; i < noteCol; i++) i: const pw.IntrinsicColumnWidth(),
      noteCol: const pw.FlexColumnWidth(),
    },
    children: [
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(width: .8))),
        children: [
          for (var i = 0; i < headers.length; i++)
            cell(headers[i], head: true, center: i >= 2 && i <= 4),
        ],
      ),
      for (final x in r.rows)
        pw.TableRow(children: [
          cell(weekdayShort[x.start.weekday - 1]),
          cell('${x.start.day.toString().padLeft(2, '0')}.'
              '${x.start.month.toString().padLeft(2, '0')}.'),
          cell(formatTime(x.start), center: true),
          cell(formatTime(x.end), center: true),
          cell(hm(x.duration), center: true),
          if (showProject) cell(text(x.project)),
          cell(text(x.note)),
        ]),
      pw.TableRow(
        decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(width: .8))),
        children: [
          cell(''),
          cell('Summe', head: true),
          cell(''),
          cell(''),
          cell(hm(r.total), center: true, head: true),
          if (showProject) cell(''),
          cell(''),
        ],
      ),
    ],
  );

  pw.Widget sums(String title, Map<String, Duration> m) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(title, style: pw.TextStyle(font: bold)),
          pw.SizedBox(height: 3),
          pw.Table(
            defaultColumnWidth: const pw.IntrinsicColumnWidth(),
            tableWidth: pw.TableWidth.min,
            children: [
              for (final e in m.entries)
                pw.TableRow(children: [
                  pw.Padding(
                      padding: const pw.EdgeInsets.only(right: 16, bottom: 3),
                      child: pw.Text(text(e.key))),
                  pw.Padding(
                      padding: const pw.EdgeInsets.only(bottom: 3),
                      child: pw.Text('${hm(e.value)} h',
                          textAlign: pw.TextAlign.right)),
                ]),
            ],
          ),
        ],
      );

  final doc = pw.Document(
    title: 'Projektbericht ${formatMonth(r.month)}',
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
      pw.Text('Projektbericht',
          style: pw.TextStyle(font: bold, fontSize: 16)),
      pw.SizedBox(height: 2),
      pw.Text('${text(r.title)} · ${formatMonth(r.month)}',
          style: const pw.TextStyle(fontSize: 12)),
      pw.SizedBox(height: 8),
      if (name != null && name.trim().isNotEmpty)
        pw.Text('Name: ${text(name.trim())}'),
      pw.Text('Zeitraum: ${formatDateShort(r.month)} – '
          '${formatDateShort(r.lastDay)}'),
      if (!r.complete)
        pw.Text('Stand: ${formatDateShort(r.today)} (Monat noch nicht '
            'abgeschlossen)'),
      pw.SizedBox(height: 10),
      if (r.rows.isEmpty)
        pw.Text('In diesem Monat ist keine Arbeitszeit darauf gebucht.')
      else ...[
        table,
        pw.SizedBox(height: 12),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          sums('Arbeitszeit', {'Gesamt': r.total}),
          if (r.byGroup.isNotEmpty) ...[
            pw.SizedBox(width: 32),
            sums('Je Gruppe', r.byGroup),
          ],
          if (showProject && r.byProject.length > 1) ...[
            pw.SizedBox(width: 32),
            sums('Je Projekt', r.byProject),
          ],
        ]),
        if (r.deducted) ...[
          pw.SizedBox(height: 6),
          pw.Text(
              'Dauer: nach anteiligem Abzug gesetzlich fehlender Pause, wie '
              'im Monatsbericht.',
              style: small),
        ],
      ],
    ],
  ));
  return doc.save();
}
