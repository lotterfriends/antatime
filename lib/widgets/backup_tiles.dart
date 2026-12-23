import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../csv_export.dart';
import '../format.dart';
import '../models.dart';
import '../pdf_report.dart';
import '../project_report.dart';
import 'project_color.dart';
import '../repository.dart';
import 'value_tile.dart';

/// Berichte (CSV, Monats- und Projektbericht als PDF), vorgeschlagen für
/// einen Monat (sonst wie bisher: CSV der laufende Monat, PDF in den ersten
/// zehn Tagen der Vormonat).
enum Report {
  csv('Als CSV exportieren', 'Arbeitszeiten eines Zeitraums, z. B. für Excel',
      Icons.table_chart_outlined),
  monthPdf('Monatsbericht als PDF', 'Zum Abgeben oder Unterschreiben',
      Icons.picture_as_pdf_outlined),
  projectPdf('Projektbericht als PDF', 'Stunden und Notizen je Projekt',
      Icons.summarize_outlined);

  const Report(this.label, this.hint, this.icon);
  final String label;
  final String hint;
  final IconData icon;

  /// Gibt es den Bericht gerade? Den Projektbericht nur, wenn auf Projekte
  /// gebucht wird.
  bool available({required bool projects}) => this != projectPdf || projects;

  Future<void> create(BuildContext context, {DateTime? month}) =>
      switch (this) {
        csv => const BackupTiles()._exportCsv(context, initialMonth: month),
        monthPdf =>
          const BackupTiles()._exportPdf(context, initialMonth: month),
        projectPdf =>
          const BackupTiles()._exportProjectPdf(context, initialMonth: month),
      };
}

/// Knopf „Berichte“ in der Leiste des Verlaufs: Menü mit den Berichten,
/// vorgeschlagen für den angezeigten [month] – beim laufenden Monat wie aus
/// den Einstellungen (Monatsbericht in den ersten zehn Tagen der Vormonat).
class ReportMenuButton extends StatelessWidget {
  const ReportMenuButton({super.key, required this.month});

  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final projects =
        context.select((AppState s) => s.data.settings.projectBooking);
    return PopupMenuButton<Report>(
      tooltip: 'Berichte',
      icon: const Icon(Icons.ios_share),
      onSelected: (r) {
        final now = DateTime.now();
        final current = month.year == now.year && month.month == now.month;
        r.create(context, month: current ? null : month);
      },
      itemBuilder: (_) => [
        for (final r in Report.values)
          if (r.available(projects: projects))
            PopupMenuItem(
              value: r,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(r.icon),
                title: Text(r.label),
                subtitle: Text(r.hint),
              ),
            ),
      ],
    );
  }
}

/// Auswahl der Berichte als Blatt (aus den Einstellungen).
Future<void> showReportsSheet(BuildContext context) {
  final projects = context.read<AppState>().data.settings.projectBooking;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final r in Report.values)
            if (r.available(projects: projects))
              ListTile(
                leading: Icon(r.icon),
                title: Text(r.label),
                subtitle: Text(r.hint),
                onTap: () {
                  Navigator.pop(c);
                  r.create(context);
                },
              ),
        ],
      ),
    ),
  );
}

/// Export und Import aller Daten und Einstellungen als JSON-Datei.
class BackupTiles extends StatelessWidget {
  const BackupTiles({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ValueTile(
          leading: const Icon(Icons.file_upload_outlined),
          title: const Text('Exportieren'),
          subtitle: const Text(
              'Arbeitszeiten, Abwesenheiten und Einstellungen als Datei sichern'),
          onTap: () => _export(context),
        ),
        ValueTile(
          leading: const Icon(Icons.file_download_outlined),
          title: const Text('Importieren'),
          subtitle: const Text('Ersetzt alle Daten durch eine Sicherung'),
          onTap: () => _import(context),
        ),
      ],
    );
  }

  Future<void> _exportProjectPdf(BuildContext context,
      {DateTime? initialMonth}) async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    // Schriften schon laden, während der Dialog offen ist.
    final fonts = _ReportFonts.load();
    final savedName = await state.loadReportName();
    if (!context.mounted) return;
    final choice = await showDialog<(DateTime, String, ProjectReportScope?)>(
      context: context,
      builder: (_) => _MonthReportDialog(
          name: savedName, projects: state.data, month: initialMonth),
    );
    if (choice == null) return;
    final (month, name, scope) = choice;
    await state.saveReportName(name);
    final pw.Font regular, bold;
    try {
      (regular, bold) = await fonts;
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Die Schrift für den Bericht konnte nicht geladen '
              'werden. Bitte Verbindung prüfen und erneut versuchen.')));
      return;
    }
    try {
      final report = buildProjectReport(
          state.data, month, scope ?? const ProjectReportScope.all());
      final bytes = await renderProjectReport(report,
          regular: regular, bold: bold, name: name);
      final uri = await FilePicker.saveFile(
        dialogTitle: 'Projektbericht speichern',
        fileName: projectReportFileName(report),
        bytes: bytes,
        mimeType: 'application/pdf',
      );
      // Im Web lädt der Browser die Datei herunter; es kommt immer null.
      if (uri == null && !kIsWeb) return;
      messenger.showSnackBar(SnackBar(
          content: Text('Projektbericht ${formatMonth(month)} '
              '(${report.title}) '
              '${kIsWeb ? 'heruntergeladen' : 'gespeichert'}')));
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('Projektbericht fehlgeschlagen: $e')));
    }
  }

  Future<void> _export(BuildContext context) async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final now = DateTime.now();
    final fileName = 'antatime-${dayKey(now)}.json';
    try {
      final uri = await FilePicker.saveFile(
        dialogTitle: 'Export speichern',
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(state.exportJson())),
        mimeType: 'application/json',
      );
      if (uri == null) return;
      messenger.showSnackBar(const SnackBar(content: Text('Export gespeichert')));
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('Export fehlgeschlagen: $e')));
    }
  }

  Future<void> _exportCsv(BuildContext context,
      {DateTime? initialMonth}) async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final today = dayOf(DateTime.now());
    final range = await showDateRangePicker(
      context: context,
      helpText: 'Zeitraum für den CSV-Export',
      saveText: 'Weiter',
      // Vorschlag: der gewählte bzw. aktuelle Monat, höchstens bis heute.
      initialDateRange: _monthRange(initialMonth ?? today, today),
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year + 3, 12, 31),
    );
    if (range == null) return;
    final from = dayOf(range.start);
    final to = dayOf(range.end);
    final csv = exportCsv(state.data, from, to);
    final fileName = 'antatime-${dayKey(from)}-bis-${dayKey(to)}.csv';
    try {
      final uri = await FilePicker.saveFile(
        dialogTitle: 'CSV-Export speichern',
        fileName: fileName,
        // Mit BOM, damit Excel die Umlaute als UTF-8 erkennt.
        bytes: Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csv)]),
        mimeType: 'text/csv',
      );
      // Im Web lädt der Browser die Datei herunter; es kommt immer null.
      if (uri == null && !kIsWeb) return;
      messenger.showSnackBar(SnackBar(
          content: Text('CSV-Export ${kIsWeb ? 'heruntergeladen' : 'gespeichert'} '
              '(${formatDateShort(from)} – ${formatDateShort(to)})')));
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('CSV-Export fehlgeschlagen: $e')));
    }
  }

  Future<void> _exportPdf(BuildContext context,
      {DateTime? initialMonth}) async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    // Schriften schon laden, während der Dialog offen ist.
    final fonts = _ReportFonts.load();
    final savedName = await state.loadReportName();
    if (!context.mounted) return;
    final choice = await showDialog<(DateTime, String, ProjectReportScope?)>(
      context: context,
      builder: (_) => _MonthReportDialog(name: savedName, month: initialMonth),
    );
    if (choice == null) return;
    final (month, name, _) = choice;
    await state.saveReportName(name);
    final pw.Font regular, bold;
    try {
      (regular, bold) = await fonts;
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Die Schrift für den Bericht konnte nicht geladen '
              'werden. Bitte Verbindung prüfen und erneut versuchen.')));
      return;
    }
    try {
      final bytes = await renderMonthReport(
        buildMonthReport(state.data, month),
        regular: regular,
        bold: bold,
        name: name,
      );
      final uri = await FilePicker.saveFile(
        dialogTitle: 'Monatsbericht speichern',
        fileName: monthReportFileName(month),
        bytes: bytes,
        mimeType: 'application/pdf',
      );
      // Im Web lädt der Browser die Datei herunter; es kommt immer null.
      if (uri == null && !kIsWeb) return;
      messenger.showSnackBar(SnackBar(
          content: Text('Monatsbericht ${formatMonth(month)} '
              '${kIsWeb ? 'heruntergeladen' : 'gespeichert'}')));
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('Monatsbericht fehlgeschlagen: $e')));
    }
  }

  Future<void> _import(BuildContext context) async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final AppData imported;
    try {
      final files = await FilePicker.pickFiles(dialogTitle: 'Sicherung wählen');
      if (files.isEmpty) return;
      final text = utf8.decode(await files.first.readAsBytes());
      imported = Repository.importJson(text);
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      return;
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('Import fehlgeschlagen: $e')));
      return;
    }
    if (!context.mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Sicherung importieren?'),
        content: Text(
          'Die Sicherung enthält ${imported.sessions.length} Arbeitszeiten und '
          '${imported.absences.length} Abwesenheiten.\n\n'
          'Alle vorhandenen Daten und Einstellungen werden ersetzt.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Importieren')),
        ],
      ),
    );
    if (ok != true) return;
    if (!await state.backupBeforeImport()) {
      if (!context.mounted || !await _confirmWithoutBackup(context)) return;
    }
    await state.importData(imported);
    messenger.showSnackBar(const SnackBar(content: Text('Import abgeschlossen')));
  }
}

/// Der aktuelle Stand ließ sich vor dem Import nicht sichern: trotzdem?
Future<bool> _confirmWithoutBackup(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ohne Sicherung importieren?'),
        content: const Text('Der aktuelle Stand ließ sich nicht sichern. Nach '
            'dem Import lässt er sich nicht zurückholen.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Trotzdem importieren')),
        ],
      ),
    ) ??
    false;

/// Der Monat von [month], höchstens bis [today].
DateTimeRange _monthRange(DateTime month, DateTime today) {
  final start = DateTime(month.year, month.month);
  final last = DateTime(month.year, month.month + 1, 0);
  return DateTimeRange(
      start: start.isAfter(today) ? today : start,
      end: last.isAfter(today) ? today : last);
}

/// Schriften für den PDF-Monatsbericht. Im Web werden Assets erst bei Bedarf
/// vom Server geholt: einmal geladen, bleiben sie im Speicher; schlägt das
/// Laden fehl (z. B. offline), wird es beim nächsten Mal erneut versucht.
abstract final class _ReportFonts {
  static Future<(pw.Font, pw.Font)>? _fonts;

  static Future<(pw.Font, pw.Font)> load() =>
      _fonts ??= _load()..then((_) {}, onError: (Object _) => _fonts = null);

  static Future<(pw.Font, pw.Font)> _load() async {
    final (regular, bold) = await (
      rootBundle.load('assets/fonts/NotoSans-Regular.ttf'),
      rootBundle.load('assets/fonts/NotoSans-Bold.ttf'),
    ).wait;
    return (pw.Font.ttf(regular), pw.Font.ttf(bold));
  }
}

/// Monat und Name für den PDF-Monatsbericht. Vorschlag: in den ersten zehn
/// Tagen eines Monats der Vormonat (zum Abgeben), sonst der laufende Monat.
///
/// Mit [projects] ist es der Dialog des Projektberichts: Zusätzlich wählt
/// man, wofür er gilt – alle Projekte, eine Gruppe oder ein Projekt (auch
/// ein archiviertes).
class _MonthReportDialog extends StatefulWidget {
  const _MonthReportDialog({required this.name, this.projects, this.month});

  final String name;

  /// Vorgeschlagener Monat; `null` = siehe oben.
  final DateTime? month;
  final AppData? projects;

  @override
  State<_MonthReportDialog> createState() => _MonthReportDialogState();
}

class _MonthReportDialogState extends State<_MonthReportDialog> {
  late final DateTime _current;
  late DateTime _month;
  late final TextEditingController _name;

  /// Gewählter Umfang des Projektberichts: `all`, `g:<Gruppe>` oder
  /// `p:<Projekt>` (`p:` = Standardprojekt).
  String _scope = 'all';

  ProjectReportScope get _reportScope => _scope.startsWith('g:')
      ? ProjectReportScope.group(_scope.substring(2))
      : _scope.startsWith('p:')
          ? ProjectReportScope.project(
              _scope.length == 2 ? null : _scope.substring(2))
          : const ProjectReportScope.all();

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _current = DateTime(today.year, today.month);
    final month = widget.month;
    _month = month != null &&
            !DateTime(month.year, month.month).isAfter(_current)
        ? DateTime(month.year, month.month)
        : today.day <= 10
            ? DateTime(today.year, today.month - 1)
            : _current;
    _name = TextEditingController(text: widget.name);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _shift(int months) =>
      setState(() => _month = DateTime(_month.year, _month.month + months));

  @override
  Widget build(BuildContext context) {
    final data = widget.projects;
    return AlertDialog(
      title: Text(data == null
          ? 'Monatsbericht als PDF'
          : 'Projektbericht als PDF'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (data != null) ...[
            DropdownButtonFormField<String>(
              initialValue: _scope,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Bericht für'),
              items: [
                const DropdownMenuItem(
                    value: 'all', child: Text('Alle Projekte')),
                for (final g in data.groups)
                  DropdownMenuItem(
                    value: 'g:${g.id}',
                    child: Text('Gruppe: ${g.name}',
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                DropdownMenuItem(
                    value: 'p:', child: ProjectLabel(data: data, id: null)),
                for (final p in [
                  ...data.selectableProjects(),
                  ...data.archivedProjectList,
                ])
                  DropdownMenuItem(
                    value: 'p:${p.id}',
                    child:
                        ProjectLabel(data: data, id: p.id, showGroup: true),
                  ),
              ],
              onChanged: (v) => setState(() => _scope = v ?? 'all'),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              IconButton(
                tooltip: 'Vorheriger Monat',
                icon: const Icon(Icons.chevron_left),
                onPressed: _month.year > 2000 ? () => _shift(-1) : null,
              ),
              Expanded(
                child: Text(formatMonth(_month),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              IconButton(
                tooltip: 'Nächster Monat',
                icon: const Icon(Icons.chevron_right),
                onPressed: _month.isBefore(_current) ? () => _shift(1) : null,
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Name (optional)',
              helperText: 'Steht im Kopf des Berichts',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen')),
        FilledButton(
            onPressed: () => Navigator.pop(context,
                (_month, _name.text, data == null ? null : _reportScope)),
            child: const Text('Erstellen')),
      ],
    );
  }
}
