import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../widgets/add_menu.dart';
import '../break_insert.dart';
import '../finish_time.dart';
import '../format.dart';
import '../labour_law.dart';
import '../models.dart';
import '../project_budget.dart';
import 'absences_screen.dart';
import '../widgets/day_timeline.dart';
import '../widgets/finish_preview_tile.dart';
import '../widgets/forgotten_stop_card.dart';
import '../widgets/hours_gauge.dart';
import '../widgets/labour_law_hints.dart';
import '../widgets/project_budget.dart';
import '../widgets/project_color.dart';
import '../widgets/project_picker.dart';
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

  /// Vorschau: Guthaben des Stundenkontos auf Tag, Woche und Monat
  /// angewendet.
  bool _preview = false;
  List<HoursPeriod> _periods = const [];

  /// Für den nächsten Start gewähltes Projekt; `null` = nichts gewählt, dann
  /// gilt [AppState.resumeProject] (nach einer Pause das letzte Projekt,
  /// sonst das Standardprojekt). Gilt für einen Start.
  ProjectChoice? _choice;

  String? _nextProject(AppState state) =>
      _choice != null ? _choice!.id : state.resumeProject;

  /// Projekt wählen: für den nächsten Start bzw. – läuft die Arbeitszeit –
  /// ab jetzt (siehe [AppState.switchProject]). Läuft sie nicht, startet das
  /// Play-Symbol eines Projekts gleich darin (wie der Start-Knopf).
  Future<void> _pickProject(AppState state) async {
    final running = state.data.running;
    final choice = await pickProject(
      context,
      state.data,
      title: running != null ? 'Projekt wechseln' : 'Projekt für den Start',
      current: running != null ? running.projectId : _nextProject(state),
      canStart: running == null,
    );
    if (choice == null || !mounted) return;
    // Was angezeigt wurde, ist gemeint: Wurde inzwischen anderswo gestartet
    // oder pausiert, gilt die Wahl für den jeweils anderen Fall nicht.
    if (running != null) {
      if (state.data.running?.id == running.id) {
        await state.switchProject(choice.id);
      }
    } else if (choice.start) {
      // Läuft sie inzwischen, startet `to: true` nichts.
      setState(() => _choice = null);
      await state.toggle(
          to: true, projectId: choice.id, chooseProject: true);
    } else {
      setState(() => _choice = choice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final calc = state.calc;
    final today = calc.statsFor(state.now);
    final hints = labourLawHints(calc, state.now);
    final balance = state.balance;
    final theme = Theme.of(context);
    final running = state.isRunning;
    final projects = state.data.settings.projectBooking;
    // Die Wahl gilt für den nächsten Start: Läuft die Arbeitszeit (auch von
    // anderswo gestartet) oder sind Projekte ausgeschaltet, ist sie
    // verbraucht – sonst bliebe sie für einen späteren Start stehen.
    // Ebenso, wenn das gewählte Projekt inzwischen archiviert oder gelöscht
    // wurde: Der Start buchte sonst stillschweigend auf das Standardprojekt.
    if (running ||
        !projects ||
        (_choice?.id != null &&
            state.data.activeProjectById(_choice!.id) == null)) {
      _choice = null;
    }
    final shownProject =
        running ? state.data.running?.projectId : _nextProject(state);
    final remaining = today.target - today.worked - today.credited;
    final factor = today.factorAt(state.now);
    // Woher der Faktor kommt: Abwesenheit und/oder Uhrzeit – ohne Addieren
    // nur der Grund, der zählt.
    final late = today.lateAt(state.now);
    final factorReasons = [
      if (today.absenceFactor != 1 &&
          (!late ||
              today.stackWorkFactors ||
              today.absenceFactor >= today.lateFactor))
        today.absenceFactorLabel,
      if (late &&
          today.lateFactor != 1 &&
          (today.stackWorkFactors || today.lateFactor > today.absenceFactor))
        'ab ${formatMinutesOfDay(today.lateWorkMinutes!)} Uhr',
    ];
    final colors = hoursPeriodColors(theme.brightness);
    // Nur aufgeklappt berechnen (der Monat braucht alle seine Tage); beim
    // Ausblenden bleibt der letzte Stand stehen.
    if (_showHours) {
      final applied =
          BalanceButton.canApply(balance) ? balance : Duration.zero;
      _periods = [
        HoursPeriod('Heute', colors[0], calc.dayStatsFor(state.now),
            applied: applied),
        HoursPeriod('Woche', colors[1], calc.weekStatsFor(state.now),
            applied: applied),
        HoursPeriod('Monat', colors[2], calc.monthStatsFor(state.now),
            applied: applied),
      ];
    }
    final periods = _periods;
    // Fällt das Guthaben weg, endet auch die Vorschau.
    final preview = _preview && BalanceButton.canApply(balance);

    return Scaffold(
      appBar: AppBar(
        title: const Text('AnTaTime'),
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
                subtitle: !today.isWorkday
                    ? null
                    : today.absence!.isOvertime
                        ? Text('${formatDuration(today.target)} h werden vom '
                            'Stundenkonto abgezogen')
                        : Text('Zählt als ${formatDuration(today.target)} h Arbeitszeit'),
              ),
            ),
          const ForgottenStopCard(),
          LabourLawHintCards(hints: hints),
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
          if (today.breaks > Duration.zero ||
              today.breakDeduction > Duration.zero)
            Center(
              child: Text(
                  [
                    if (today.breaks > Duration.zero)
                      'Pausen ${formatDuration(today.breaks)}',
                    if (today.breakDeduction > Duration.zero)
                      '${formatDuration(today.breakDeduction)} Pause abgezogen',
                  ].join(' · '),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline)),
            ),
          if (factor != 1)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: theme.colorScheme.tertiaryContainer,
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Text(
                      'Faktor × ${formatFactor(factor)}'
                      '${factorReasons.isEmpty ? '' : ' (${factorReasons.join(', ')})'}',
                      style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onTertiaryContainer),
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 24),
          Center(
            child: HoursGauge(
              periods: periods,
              visible: _showHours,
              preview: preview,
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
                    onPressed: () {
                      if (running || !projects) {
                        state.toggle(to: !running);
                        return;
                      }
                      state.toggle(
                          to: true,
                          projectId: _nextProject(state),
                          chooseProject: true);
                      setState(() => _choice = null);
                    },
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
          if (!running && !state.stoppedToday)
            const Center(child: _PauseSince()),
          if (projects)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Center(
                child: ProjectChip(
                  name: state.data.projectName(shownProject),
                  color: state.data.showProjectColors
                      ? projectColor(theme, state.data, shownProject)
                      : null,
                  tooltip: running
                      ? 'Projekt wechseln'
                      : 'Projekt für den nächsten Start wählen',
                  onPressed: () => _pickProject(state),
                ),
              ),
            ),
          if (state.data.budgetOf(shownProject) != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: ProjectBudgetInfo(
                      status: budgetStatus(
                          state.data, shownProject, state.usageByProject)!),
                ),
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
                    subtitle: Text(!_showHours
                        ? 'Tippen für Tag, Woche und Monat'
                        : preview
                            ? 'Vorschau: Guthaben eingerechnet'
                            : 'Tag, Woche und Monat ausblenden'),
                    // Aufgeklappt schaltet die Zahl die Vorschau um,
                    // zugeklappt klappt sie gleich mit Vorschau auf.
                    trailing: BalanceButton(
                      balance: balance,
                      active: _showHours && preview,
                      onTap: () => setState(() {
                        _preview = !_showHours || !_preview;
                        _showHours = true;
                      }),
                    ),
                    onTap: () => setState(() => _showHours = !_showHours),
                  ),
                ),
                FinishPreviewReveal(
                    preview: _showHours && preview
                        ? finishPreview(calc, balance)
                        : null),
                HoursLegendReveal(
                    periods: periods, visible: _showHours, preview: preview),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const DayListHeader(title: 'Heute erfasst'),
          DayTimeline(stats: today, now: state.now),
        ],
      ),
    );
  }
}

/// „Pause seit 12:32“ während einer Pause. Wer „Pause“ zu spät gedrückt
/// hat, verlegt ihren Beginn hier vor (oder wählt die Uhrzeit) – ohne
/// nachzuerfassen. Nach „Feierabend“ und ohne Arbeitszeit heute unsichtbar.
class _PauseSince extends StatelessWidget {
  const _PauseSince();

  Future<void> _set(
      BuildContext context, WorkSession last, DateTime start) async {
    final messenger = ScaffoldMessenger.of(context);
    final error = await context
        .read<AppState>()
        .setPauseStart(last.id, start, expectedEnd: last.end!);
    if (error == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(error)));
  }

  Future<void> _pick(BuildContext context, WorkSession last) async {
    final end = last.end!;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(end),
      helpText: 'Pause seit',
    );
    if (t == null || !context.mounted) return;
    await _set(context, last,
        DateTime(end.year, end.month, end.day, t.hour, t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final last = pausedAfter(state.data.sessions, state.now);
    if (last == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final end = last.end!;
    return MenuAnchor(
      menuChildren: [
        for (final step in pauseBackdateSteps)
          MenuItemButton(
            // Nur, solange die Arbeitszeit davor dabei nicht verschwindet.
            onPressed:
                validatePauseStart(last, end.subtract(step), state.now) == null
                    ? () => _set(context, last, end.subtract(step))
                    : null,
            child: Text('${step.inMinutes} min früher '
                '(${formatTime(end.subtract(step))})'),
          ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.schedule),
          onPressed: () => _pick(context, last),
          child: const Text('Uhrzeit wählen …'),
        ),
      ],
      builder: (context, menu, _) => Tooltip(
        message: 'Beginn der Pause ändern',
        child: TextButton.icon(
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.onSurfaceVariant),
          icon: const Icon(Icons.coffee_outlined, size: 18),
          label: Text('Pause seit ${formatTime(end)}'),
        ),
      ),
    );
  }
}
