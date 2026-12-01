import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../format.dart';
import 'absences_screen.dart';
import '../widgets/break_editor.dart';
import '../widgets/day_timeline.dart';
import '../widgets/hours_gauge.dart';
import '../widgets/session_editor.dart';
import '../widgets/value_tile.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  /// Stundenkonto aufgeklappt: Ringe um den Hauptknopf und die Zeilen für
  /// Tag, Woche und Monat darunter.
  bool _showHours = false;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final calc = state.calc;
    final today = calc.statsFor(state.now);
    final balance = state.balance;
    final theme = Theme.of(context);
    final running = state.isRunning;
    final remaining = today.target - today.worked - today.credited;
    final week =
        state.data.settings.showWeekHours ? calc.weekStatsFor(state.now) : null;
    final colors = hoursPeriodColors(theme.brightness);
    // Nur aufgeklappt berechnen (der Monat braucht alle seine Tage).
    final periods = !_showHours
        ? const <HoursPeriod>[]
        : [
            HoursPeriod('Heute', colors[0], calc.dayStatsFor(state.now)),
            HoursPeriod('Woche', colors[1], calc.weekStatsFor(state.now)),
            HoursPeriod('Monat', colors[2], calc.monthStatsFor(state.now)),
          ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('AnTaTime'),
        actions: [
          IconButton(
            tooltip: 'Pause nacherfassen',
            icon: const Icon(Icons.coffee_outlined),
            onPressed: () => showBreakEditor(context),
          ),
          IconButton(
            tooltip: 'Arbeitszeit nacherfassen',
            icon: const Icon(Icons.more_time),
            onPressed: () => showSessionEditor(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(formatDate(state.now), style: theme.textTheme.titleMedium),
          ),
          if (today.absence != null)
            Card(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              color: theme.colorScheme.tertiaryContainer,
              child: ListTile(
                leading: Icon(absenceIcon(today.absence!.type)),
                title: Text('Heute: ${today.absence!.label}'),
                subtitle: today.isWorkday
                    ? Text('Zählt als ${formatDuration(today.target)} h Arbeitszeit')
                    : null,
              ),
            ),
          const SizedBox(height: 24),
          Center(
            child: Text(
              formatClock(today.worked),
              style: theme.textTheme.displayMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                fontWeight: FontWeight.w300,
              ),
            ),
          ),
          Center(
            child: Text(
              today.isWorkday
                  ? 'Soll ${formatDuration(today.target)} · ${remaining > Duration.zero ? 'noch ${formatDuration(remaining)}' : 'Überstunden ${formatDuration(-remaining)}'}'
                  : 'Freier Tag',
              style: theme.textTheme.bodyLarge,
            ),
          ),
          if (today.breaks > Duration.zero)
            Center(
              child: Text('Pausen ${formatDuration(today.breaks)}',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline)),
            ),
          const SizedBox(height: 24),
          Center(
            child: HoursGauge(
              periods: periods,
              visible: _showHours,
              childSize: 120,
              child: Semantics(
                button: true,
                label: running
                    ? 'Arbeitszeit pausieren'
                    : 'Arbeitszeit starten',
                excludeSemantics: true,
                child: Tooltip(
                  message: running
                      ? 'Arbeitszeit pausieren'
                      : 'Arbeitszeit starten',
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      backgroundColor: running
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary,
                    ),
                    // Was angezeigt wird, ist gemeint – auch wenn der Stand
                    // inzwischen anderswo geändert wurde.
                    onPressed: () => state.toggle(to: !running),
                    child: Icon(running ? Icons.pause : Icons.play_arrow,
                        size: 64),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            // Bildschirmleser lesen schon die Beschriftung des Knopfs.
            child: ExcludeSemantics(
              child: Text(running ? 'Pause' : 'Start',
                  style: theme.textTheme.titleMedium),
            ),
          ),
          const SizedBox(height: 24),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Semantics(
                  expanded: _showHours,
                  child: ValueTile(
                    leading:
                        const Icon(Icons.account_balance_wallet_outlined),
                    title: const Text('Stundenkonto'),
                    subtitle: Text(_showHours
                        ? 'Tag, Woche und Monat ausblenden'
                        : 'Tippen für Tag, Woche und Monat'),
                    trailing: Text(
                      formatSigned(balance),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: balance.isNegative
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary,
                      ),
                    ),
                    onTap: () => setState(() => _showHours = !_showHours),
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _showHours
                      ? HoursLegend(periods)
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
          if (week != null) _WeekCard(week),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text('Heute erfasst', style: theme.textTheme.titleSmall),
          ),
          DayTimeline(stats: today, now: state.now),
        ],
      ),
    );
  }
}

/// Soll und Ist der laufenden Woche (siehe `Settings.showWeekHours`).
/// Feiertage und Abwesenheiten zählen wie gearbeitet – wie beim Tag.
class _WeekCard extends StatelessWidget {
  const _WeekCard(this.week);

  final ({Duration target, Duration worked, Duration credited}) week;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = week.worked + week.credited;
    final remaining = week.target - done;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: ValueTile(
        leading: const Icon(Icons.date_range_outlined),
        title: const Text('Diese Woche'),
        subtitle: Text('Soll ${formatDuration(week.target)} · '
            '${remaining > Duration.zero ? 'noch ${formatDuration(remaining)}' : 'Überstunden ${formatDuration(-remaining)}'}'),
        trailing: Text(
          formatDuration(done),
          style: theme.textTheme.headlineSmall,
        ),
      ),
    );
  }
}
