import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../format.dart';
import '../labour_law.dart';
import '../models.dart';
import '../widgets/add_menu.dart';
import '../widgets/day_timeline.dart';
import '../widgets/labour_law_hints.dart';
import 'absences_screen.dart';

class DayScreen extends StatelessWidget {
  const DayScreen({super.key, required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final stats = state.calc.statsFor(day);
    final theme = Theme.of(context);

    Widget row(String label, String value, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label),
              Text(value,
                  style: theme.textTheme.titleMedium?.copyWith(color: color)),
            ],
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(formatDate(day)),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Card(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (stats.breakDeduction > Duration.zero) ...[
                    row('Erfasst', formatDuration(stats.grossWorked)),
                    row('Pause abgezogen (§ 4 ArbZG)',
                        formatSigned(-stats.breakDeduction)),
                  ],
                  row('Gearbeitet', formatDuration(stats.worked)),
                  if (stats.absenceBonus != Duration.zero)
                    row('Zuschlag ${stats.absenceFactorLabel} '
                            '(× ${formatFactor(stats.absenceFactor)})',
                        formatSigned(stats.absenceBonus)),
                  if (stats.lateBonus != Duration.zero)
                    row('Zuschlag ab ${formatMinutesOfDay(stats.lateWorkMinutes!)} Uhr '
                            '(× ${formatFactor(stats.lateFactor)})',
                        formatSigned(stats.lateBonus)),
                  row('Pausen', formatDuration(stats.breaks)),
                  row('Soll', formatDuration(stats.target)),
                  if (stats.credited > Duration.zero)
                    row('Gutschrift (${stats.absence!.label})',
                        formatDuration(stats.credited)),
                  if (stats.overtimeTaken > Duration.zero)
                    row('Gutschrift (${stats.absence!.label})', 'keine'),
                  const Divider(),
                  row('Differenz', formatSigned(stats.diff),
                      color: stats.diff.isNegative
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary),
                ],
              ),
            ),
          ),
          LabourLawHintCards(
              hints: labourLawHints(state.calc, day),
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 12)),
          if (stats.halfHoliday != null)
            ListTile(
              leading: Icon(absenceIcon(AbsenceType.holiday)),
              title: Text(stats.halfHoliday!.label),
              subtitle: const Text('Halber Feiertag – halbes Soll'),
            ),
          if (stats.absence != null)
            ListTile(
              leading: Icon(absenceIcon(stats.absence!.type)),
              title: Text(stats.absence!.label),
              subtitle: Text(stats.absence!.isHoliday
                  ? (stats.absence!.id.startsWith('holiday-')
                      ? 'Gesetzlicher Feiertag'
                      : 'Ganzer Tag frei')
                  : '${formatDateShort(stats.absence!.from)} – ${formatDateShort(stats.absence!.to)}'
                      '${stats.overtimeTaken > Duration.zero ? '\nSoll geht vom Stundenkonto ab' : ''}'),
              onTap: stats.absence!.isHoliday
                  ? null
                  : () => showAbsenceEditor(context, absence: stats.absence),
            )
          else
            ListTile(
              leading: const Icon(Icons.event_available),
              title: const Text('Abwesenheit eintragen'),
              onTap: () => showAbsenceEditor(context, day: day),
            ),
          const Divider(),
          DayListHeader(title: 'Erfasst', day: day),
          DayTimeline(stats: stats, now: state.now),
        ],
      ),
    );
  }
}
