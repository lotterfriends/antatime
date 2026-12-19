import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../click_cursor.dart';
import '../../format.dart';
import '../../models.dart';
import '../../widgets/time_field.dart';
import '../../widgets/value_tile.dart';
import 'settings_common.dart';

/// Einstellungen → Arbeitszeit & Stundenkonto: die Arbeitszeitmodelle sowie
/// Startwert und Beginn des Stundenkontos.
class WorkTimeSettingsPage extends StatelessWidget {
  const WorkTimeSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>().data.settings;
    final theme = Theme.of(context);
    return SettingsPage(
      title: 'Arbeitszeit & Stundenkonto',
      footer: const [
        'An Arbeitstagen ohne Eintrag werden die Tagesstunden vom '
            'Stundenkonto abgezogen. Arbeit an freien Tagen zählt komplett '
            'als Überstunden.',
      ],
      children: [
        const SettingsSection('Arbeitszeit'),
        const _WorkTimeModels(),
        const SettingsSection('Stundenkonto'),
        ValueTile(
          leading: const Icon(Icons.account_balance_wallet_outlined),
          title: const Text('Startwert'),
          subtitle: const Text('Übertrag beim Erfassungsbeginn'),
          trailing: Text(
              '${formatSigned(Duration(minutes: s.startBalanceMinutes))} h',
              style: theme.textTheme.titleMedium),
          onTap: () async {
            final v = await askHours(
              context,
              title: 'Startwert Stundenkonto',
              hint: 'z. B. 12:30 oder -4',
              initial: formatSigned(Duration(minutes: s.startBalanceMinutes))
                  .replaceAll('−', '-'),
              allowNegative: true,
            );
            if (v != null && context.mounted) {
              await changeSettings(context, (x) => x.startBalanceMinutes = v);
            }
          },
        ),
        ValueTile(
          leading: const Icon(Icons.flag_outlined),
          title: const Text('Erfassungsbeginn'),
          subtitle: const Text('Ab diesem Tag wird das Konto berechnet'),
          trailing: Text(formatDateShort(s.startDate),
              style: theme.textTheme.titleMedium),
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: s.startDate,
              firstDate: DateTime(2000),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (d != null && context.mounted) {
              await changeSettings(context, (x) => x.startDate = d);
            }
          },
        ),
      ],
    );
  }
}

/// Das heute geltende Arbeitszeitmodell.
Settings currentWorkTime(Settings s) {
  final today = dayOf(DateTime.now());
  final models = s.workTimeModels();
  return (models.where((m) => m.covers(today)).firstOrNull ?? models.last)
      .settings;
}

/// Arbeitszeitmodelle (Wochen-/Tagesstunden, Arbeitstage) mit ihrem
/// Gültigkeitszeitraum; dazu ein Knopf für ein neues Modell ab einem Tag.
class _WorkTimeModels extends StatelessWidget {
  const _WorkTimeModels();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final models = state.data.settings.workTimeModels();
    final today = dayOf(DateTime.now());
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final m in models)
          ListTile(
            mouseCursor: clickCursor,
            leading: Icon(m.covers(today)
                ? Icons.work_history_outlined
                : m.from != null && m.from!.isAfter(today)
                    ? Icons.update
                    : Icons.history),
            title: Text(workTimeSummary(m.settings)),
            subtitle: Text('${workTimeRange(m)}\n'
                '${m.settings.manualDailyHours ? 'Tagesstunden je Tag festgelegt' : '${formatDuration(Duration(minutes: m.settings.dailyTargetMinutes))} h pro Arbeitstag'}'),
            isThreeLine: true,
            trailing: m.covers(today)
                ? Text('aktuell',
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: theme.colorScheme.primary))
                : m.from != null && m.from!.isAfter(today)
                    ? Text('geplant',
                        style: theme.textTheme.labelMedium
                            ?.copyWith(color: theme.colorScheme.tertiary))
                    : null,
            onTap: () => _showWorkTimeEditor(context, model: m),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Arbeitszeit ändern'),
              onPressed: () => _showWorkTimeEditor(context),
            ),
          ),
        ),
      ],
    );
  }
}

/// Kurzfassung eines Arbeitszeitmodells, z. B. „30 h · Mo–Do“.
String workTimeSummary(Settings s) =>
    '${formatHoursNumber(s.weeklyTargetMinutes / 60)} h · '
    '${formatWorkdaySet(s.workdays)}';

/// Gültigkeit eines Arbeitszeitmodells, z. B. „ab 01.03.2026“ oder „seit
/// Erfassungsbeginn bis 28.02.2026“.
String workTimeRange(WorkTimeModel m) =>
    '${m.from == null ? 'seit Erfassungsbeginn' : 'ab ${formatDateShort(m.from!)}'}'
    '${m.until == null ? '' : ' bis ${formatDateShort(m.until!)}'}';

/// Öffnet das Blatt für ein neues Arbeitszeitmodell oder zum Bearbeiten von
/// [model].
Future<void> _showWorkTimeEditor(BuildContext context, {WorkTimeModel? model}) {
  final state = context.read<AppState>();
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => ChangeNotifierProvider.value(
      value: state,
      child: _WorkTimeEditor(model: model),
    ),
  );
}

class _WorkTimeEditor extends StatefulWidget {
  const _WorkTimeEditor({this.model});

  /// Das bearbeitete Modell; `null` = neues Modell.
  final WorkTimeModel? model;

  @override
  State<_WorkTimeEditor> createState() => _WorkTimeEditorState();
}

class _WorkTimeEditorState extends State<_WorkTimeEditor> {
  late final Settings _draft;

  /// Gültig ab; `null` = seit Erfassungsbeginn.
  DateTime? _from;
  bool _saving = false;

  Settings get _settings => context.read<AppState>().data.settings;

  /// Das erste Modell gilt immer seit Erfassungsbeginn.
  bool get _fixedStart =>
      widget.model != null && widget.model!.from == null;

  @override
  void initState() {
    super.initState();
    final s = _settings;
    final today = dayOf(DateTime.now());
    final models = s.workTimeModels();
    final base = widget.model ??
        models.where((m) => m.covers(today)).firstOrNull ??
        models.last;
    _draft = Settings.fromJson(base.settings.toJson());
    _from = widget.model != null
        ? widget.model!.from
        : today.isAfter(s.startDate)
            ? today
            : null;
  }

  void _edit(void Function(Settings x) change) =>
      setState(() => change(_draft));

  Future<void> _pickFrom() async {
    final s = _settings;
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      helpText: 'Gültig ab',
      initialDate:
          _from != null && _from!.isAfter(s.startDate) ? _from! : s.startDate,
      firstDate: s.startDate,
      lastDate: DateTime(now.year + 3, 12, 31),
    );
    if (d == null) return;
    setState(() => _from = d.isAfter(s.startDate) ? dayOf(d) : null);
  }

  /// Das nächste spätere Modell (ohne das bearbeitete), bis zu dem dieses
  /// gilt.
  WorkTimeModel? get _next => _settings
      .workTimeModels()
      .where((m) =>
          m.from != null &&
          m.from != widget.model?.from &&
          (_from == null || m.from!.isAfter(_from!)))
      .firstOrNull;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await context
          .read<AppState>()
          .saveWorkTimeModel(_from, _draft.workTimeValues(), old: widget.model);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final state = context.read<AppState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Arbeitszeitmodell löschen?'),
        content: const Text('In diesem Zeitraum gilt dann wieder das '
            'vorige Arbeitszeitmodell.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Löschen')),
        ],
      ),
    );
    if (ok != true) return;
    await state.deleteWorkTimeModel(widget.model!.from!);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = _draft;
    final theme = Theme.of(context);
    final next = _next;
    final today = dayOf(DateTime.now());
    final past = _from == null || _from!.isBefore(today);
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              widget.model == null
                  ? 'Arbeitszeit ändern'
                  : 'Arbeitszeitmodell bearbeiten',
              style: theme.textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: TimeField(
              label: 'Gültig ab',
              value: _from == null
                  ? 'Erfassungsbeginn (${formatDateShort(_settings.startDate)})'
                  : formatDate(_from!),
              small: true,
              onTap: _fixedStart ? null : _pickFrom,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
            child: Text(
              [
                if (next != null)
                  'Gilt bis zum nächsten Modell ab ${formatDateShort(next.from!)}.'
                else
                  'Gilt bis auf Weiteres.',
                if (past)
                  'Das Stundenkonto wird ab diesem Tag neu berechnet.',
              ].join(' '),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
          ValueTile(
            leading: const Icon(Icons.date_range),
            title: const Text('Wochenstunden'),
            subtitle: Text(s.manualDailyHours
                ? 'Soll pro Woche'
                : 'Ändert die Tagesstunden entsprechend'),
            trailing: Text('${formatHoursNumber(s.weeklyHours)} h',
                style: theme.textTheme.titleMedium),
            onTap: () async {
              final v = await askHours(context,
                  title: 'Wochenstunden',
                  hint: 'z. B. 40 oder 38:30',
                  initial: formatHoursNumber(s.weeklyHours));
              if (v != null) {
                if (!mounted) return;
                _edit((x) {
                  x.weeklyHours = v / 60;
                  if (x.workdays.isNotEmpty) {
                    x.dailyHours = x.weeklyHours / x.workdays.length;
                  }
                });
              }
            },
          ),
          ValueTile(
            leading: const Icon(Icons.today),
            title: const Text('Tagesstunden'),
            subtitle: Text(s.manualDailyHours
                ? 'Wird je Arbeitstag festgelegt'
                : 'Soll pro Arbeitstag'),
            enabled: !s.manualDailyHours,
            trailing: s.manualDailyHours
                ? null
                : Text(
                    '${formatDuration(Duration(minutes: s.dailyTargetMinutes))} h',
                    style: theme.textTheme.titleMedium),
            onTap: () async {
              final v = await askHours(context,
                  title: 'Tagesstunden',
                  hint: 'z. B. 8 oder 7:42',
                  initial:
                      formatDuration(Duration(minutes: s.dailyTargetMinutes)));
              if (v != null) {
                if (!mounted) return;
                _edit((x) {
                  x.dailyHours = v / 60;
                  x.weeklyHours = x.dailyHours * x.workdays.length;
                });
              }
            },
          ),
          SettingSwitchTile(
            secondary: const Icon(Icons.tune),
            title: const Text('Tagesstunden je Tag festlegen'),
            subtitle: const Text('Für jeden Arbeitstag eine eigene Soll-Zeit'),
            value: s.manualDailyHours,
            onChanged: (v) => _edit((x) {
              x.manualDailyHours = v;
              if (v) {
                // Noch nicht festgelegte Tage starten mit den Tagesstunden.
                for (final wd in x.workdays) {
                  x.dailyMinutes.putIfAbsent(wd, () => x.dailyTargetMinutes);
                }
              }
            }),
          ),
          if (s.manualDailyHours) ...[
            for (final wd in s.workdays.toList()..sort())
              ValueTile(
                contentPadding: const EdgeInsets.only(left: 72, right: 16),
                dense: true,
                title: Text(_weekdayLong[wd - 1]),
                trailing: Text(
                    '${formatDuration(Duration(minutes: s.targetMinutesOn(wd)))} h',
                    style: theme.textTheme.titleMedium),
                onTap: () async {
                  final v = await askHours(context,
                      title: 'Tagesstunden ${_weekdayLong[wd - 1]}',
                      hint: 'z. B. 8 oder 7:42',
                      initial: formatDuration(
                          Duration(minutes: s.targetMinutesOn(wd))));
                  if (v != null) {
                    if (!mounted) return;
                    _edit((x) => x.dailyMinutes[wd] = v);
                  }
                },
              ),
            if (s.dailyMinutesMismatch)
              _DailyMinutesWarning(s,
                  onFix: () => _edit(
                      (x) => x.weeklyHours = x.weeklyTargetMinutes / 60)),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('Arbeitstage', style: theme.textTheme.bodyLarge),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var wd = 1; wd <= 7; wd++)
                  FilterChip(
                    mouseCursor: clickCursor,
                    label: Text(weekdayShort[wd - 1]),
                    selected: s.workdays.contains(wd),
                    onSelected: (sel) => _edit((x) {
                      if (sel) {
                        x.workdays.add(wd);
                      } else {
                        x.workdays.remove(wd);
                      }
                      if (x.manualDailyHours) {
                        // Wochenstunden bleiben; passt die Summe nicht mehr,
                        // wird gewarnt.
                        if (sel) {
                          x.dailyMinutes
                              .putIfAbsent(wd, () => x.dailyTargetMinutes);
                        }
                        return;
                      }
                      // Tagesstunden bleiben, Wochenstunden passen sich an.
                      x.weeklyHours = x.dailyHours * x.workdays.length;
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (widget.model != null && !_fixedStart)
                  TextButton.icon(
                    onPressed: _saving ? null : _delete,
                    style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.error),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Löschen'),
                  )
                else
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Abbrechen')),
                FilledButton(
                    onPressed: _saving ? null : _save,
                    child: const Text('Speichern')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _weekdayLong = [
  'Montag',
  'Dienstag',
  'Mittwoch',
  'Donnerstag',
  'Freitag',
  'Samstag',
  'Sonntag',
];

/// Warnung, wenn die je Tag festgelegten Stunden nicht die Wochenstunden
/// ergeben – mit Knopf, die Wochenstunden an die Summe anzupassen.
class _DailyMinutesWarning extends StatelessWidget {
  const _DailyMinutesWarning(this.s, {required this.onFix});
  final Settings s;

  /// Setzt die Wochenstunden auf die Summe der Tagesstunden.
  final VoidCallback onFix;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sum = Duration(minutes: s.weeklyTargetMinutes);
    final weekly = Duration(minutes: (s.weeklyHours * 60).round());
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded,
                    color: scheme.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Die Tagesstunden ergeben zusammen '
                    '${formatDuration(sum)} h, die Wochenstunden betragen '
                    '${formatDuration(weekly)} h. Das Stundenkonto rechnet '
                    'mit den Tagesstunden.',
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              ],
            ),
            TextButton(
              onPressed: onFix,
              child: Text('Wochenstunden auf ${formatDuration(sum)} h setzen'),
            ),
          ],
        ),
      ),
    );
  }
}
