import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import '../year_report.dart';
import 'balance_chart.dart';
import 'project_color.dart';

/// Jahresauswertung im Verlauf: Entwicklung des Stundenkontos,
/// Durchschnittszeiten, Verteilung auf Projekte und die Monate als Tabelle.
class HistoryYearView extends StatefulWidget {
  const HistoryYearView({
    super.key,
    required this.year,
    required this.onYear,
    required this.onMonth,
  });

  final int year;
  final ValueChanged<int> onYear;

  /// Ein Monat der Tabelle wurde angetippt.
  final ValueChanged<DateTime> onMonth;

  @override
  State<HistoryYearView> createState() => _HistoryYearViewState();
}

class _HistoryYearViewState extends State<HistoryYearView> {
  YearReport? _report;
  AppData? _reportData;
  DateTime? _reportMinute;

  /// Bei laufender Zeit ändert sich der Zustand jede Sekunde; angezeigt
  /// werden aber nur Minuten. Das ganze Jahr wird deshalb höchstens einmal je
  /// Minute neu berechnet.
  YearReport _reportOf(AppState state) {
    final n = state.now;
    final minute = DateTime(n.year, n.month, n.day, n.hour, n.minute);
    final cached = _report;
    if (cached != null &&
        cached.year == widget.year &&
        identical(_reportData, state.data) &&
        _reportMinute == minute) {
      return cached;
    }
    _reportData = state.data;
    _reportMinute = minute;
    return _report = buildYearReport(state.calc, widget.year);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final data = state.data;
    final r = _reportOf(state);
    final averages = r.averages;
    final projects = data.settings.projectBooking && data.projects.isNotEmpty;

    return Column(
      children: [
        Row(
          children: [
            IconButton(
                tooltip: 'Vorheriges Jahr',
                onPressed: widget.year <= firstReportYear(data)
                    ? null
                    : () => widget.onYear(widget.year - 1),
                icon: const Icon(Icons.chevron_left)),
            Expanded(
              child: Text('${widget.year}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium),
            ),
            IconButton(
                tooltip: 'Nächstes Jahr',
                onPressed: widget.year >= state.now.year
                    ? null
                    : () => widget.onYear(widget.year + 1),
                icon: const Icon(Icons.chevron_right)),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 16,
              children: [
                Text('Gearbeitet: ${formatDuration(r.worked)} h'),
                if (r.balances.isNotEmpty)
                  Text('Saldo: ${formatSigned(r.diff)} h',
                      style: TextStyle(color: _signColor(theme, r.diff))),
              ],
            ),
          ),
        ),
        const Divider(),
        Expanded(
          child: SingleChildScrollView(
            key: ValueKey(widget.year),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _Heading('Stundenkonto'),
                    if (r.balances.isEmpty)
                      Text('Das Stundenkonto beginnt erst am '
                          '${formatDateShort(data.settings.startDate)}.')
                    else
                      BalanceChart(report: r),
                    if (averages != null) ...[
                      const _Heading('Durchschnitt'),
                      _Averages(averages),
                    ],
                    if (projects && r.byProject.isNotEmpty) ...[
                      const _Heading('Projekte'),
                      for (final p in r.byProject)
                        _ProjectShare(
                          data: data,
                          id: p.id,
                          worked: p.worked,
                          total: r.byProject.fold(
                              Duration.zero, (sum, x) => sum + x.worked),
                        ),
                    ],
                    const _Heading('Monate'),
                    _Months(months: r.months, onMonth: widget.onMonth),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

Color _signColor(ThemeData theme, Duration d) =>
    d.isNegative ? theme.colorScheme.error : theme.colorScheme.primary;

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Semantics(
          header: true,
          child: Text(text, style: Theme.of(context).textTheme.titleMedium),
        ),
      );
}

class _Averages extends StatelessWidget {
  const _Averages(this.averages);

  final YearAverages averages;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final a = averages;
    final values = [
      ('Arbeitszeit', '${formatDuration(a.worked)} h'),
      ('Pause', '${formatDuration(a.breaks)} h'),
      if (a.startMinutes case final m?) ('Beginn', formatMinutesOfDay(m)),
      if (a.endMinutes case final m?) ('Feierabend', formatMinutesOfDay(m)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(builder: (context, box) {
          // Vier nebeneinander, bei wenig Platz oder großer Schrift zwei.
          final room = box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
          final width = box.maxWidth / (room >= 480 ? 4 : 2);
          return Wrap(
            runSpacing: 12,
            children: [
              for (final (label, value) in values)
                SizedBox(
                  width: width,
                  child: MergeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: muted),
                        Text(value, style: theme.textTheme.titleLarge),
                      ],
                    ),
                  ),
                ),
            ],
          );
        }),
        const SizedBox(height: 8),
        Text(
            a.days == 1
                ? 'Aus einem Tag mit Arbeitszeit, ohne heute'
                : 'Aus ${a.days} Tagen mit Arbeitszeit, ohne heute',
            style: muted),
      ],
    );
  }
}

/// Anteil eines Projekts: Name, Stunden und Prozent, darunter der Anteil
/// als Balken.
class _ProjectShare extends StatelessWidget {
  const _ProjectShare({
    required this.data,
    required this.id,
    required this.worked,
    required this.total,
  });

  final AppData data;
  final String? id;
  final Duration worked;
  final Duration total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = worked.inMicroseconds / total.inMicroseconds * 100;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Bei wenig Platz stehen die Zahlen unter dem Namen.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  ProjectLabel(data: data, id: id, showGroup: true),
                  Text('${formatDuration(worked)} h · '
                      '${percent < 1 ? '< 1' : percent.round()} %'),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Container(
              height: 8,
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(4),
              ),
              child: FractionallySizedBox(
                widthFactor: (percent / 100).clamp(0.01, 1.0),
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: data.showProjectColors
                        ? projectColor(theme, data, id)
                        : theme.colorScheme.primary,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Die Monate mit Arbeitszeit, Saldo und Kontostand. Ein Tipp öffnet den
/// Monat.
class _Months extends StatelessWidget {
  const _Months({required this.months, required this.onMonth});

  final List<YearMonth> months;
  final ValueChanged<DateTime> onMonth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final head = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    Widget row(List<Widget> cells) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              for (final (i, cell) in cells.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(flex: i == 0 ? 2 : 3, child: cell),
              ],
            ],
          ),
        );
    Text number(String text, [TextStyle? style]) =>
        Text(text, textAlign: TextAlign.end, style: style);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row([
          const SizedBox(),
          number('Arbeit', head),
          number('Saldo', head),
          number('Konto', head),
        ]),
        for (final m in months) ...[
          const Divider(height: 1),
          InkWell(
            onTap: () => onMonth(m.month),
            child: Semantics(
              button: true,
              child: row([
                Text(DateFormat.MMM('de_DE').format(m.month)),
                number(formatDuration(m.worked)),
                if (m.diff case final d?)
                  number(formatSigned(d), TextStyle(color: _signColor(theme, d)))
                else
                  number('–'),
                number(m.balance == null ? '–' : formatSigned(m.balance!)),
              ]),
            ),
          ),
        ],
      ],
    );
  }
}
