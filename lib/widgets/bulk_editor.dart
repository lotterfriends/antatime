import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../bulk_entry.dart';
import '../format.dart';
import '../models.dart';
import 'time_field.dart';

/// Blatt zum Nacherfassen für mehrere Tage: Zeitraum, Arbeitszeit und Pause
/// wählen – eingetragen wird an jedem Tag des Zeitraums, an dem noch nichts
/// erfasst ist (siehe [planBulkEntry]). Welche Tage das sind und welche
/// ausgelassen werden, steht vor dem Speichern darunter.
///
/// [month] ist der im Verlauf gezeigte Monat: Er ist als Zeitraum vorbelegt
/// (höchstens bis gestern).
Future<void> showBulkEditor(BuildContext context, {DateTime? month}) {
  final state = context.read<AppState>();
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => ChangeNotifierProvider.value(
      value: state,
      child: _BulkEditor(month: month),
    ),
  );
}

class _BulkEditor extends StatefulWidget {
  const _BulkEditor({this.month});

  final DateTime? month;

  @override
  State<_BulkEditor> createState() => _BulkEditorState();
}

class _BulkEditorState extends State<_BulkEditor> {
  late DateTimeRange _range;
  late TimeOfDay _from;
  late TimeOfDay _to;
  bool _withBreak = true;
  late TimeOfDay _breakFrom;
  late TimeOfDay _breakTo;
  bool _onlyWorkdays = true;

  /// Fehler vom Speichern – bis zur nächsten Eingabe.
  String? _error;
  bool _saving = false;

  /// Zuletzt berechneter Plan mit dem, wovon er abhängt – der Zustand
  /// meldet sich laufend (die Uhr tickt), neu geplant wird nur bei
  /// geänderter Eingabe oder geänderten Daten.
  BulkPlan? _plan;
  Object? _planKey;

  static const _defaultBreak = 30;

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    final today = dayOf(DateTime.now());
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final m = widget.month ?? DateTime(today.year, today.month);
    final first = DateTime(m.year, m.month);
    final lastOfMonth = DateTime(m.year, m.month + 1, 0);
    var last = lastOfMonth.isAfter(yesterday) ? yesterday : lastOfMonth;
    // Am Monatsersten gibt es im Monat noch keinen vergangenen Tag.
    if (last.isBefore(first)) last = first;
    _range = DateTimeRange(start: first, end: last);
    // Ein Tag mit dem Soll des Tages: 8 Uhr, halbe Stunde Pause um 12.
    final target = state.calc.settingsFor(last).dailyTargetMinutes;
    final end = (8 * 60 + target + _defaultBreak).clamp(8 * 60 + 60, 23 * 60);
    _from = const TimeOfDay(hour: 8, minute: 0);
    _to = TimeOfDay(hour: end ~/ 60, minute: end % 60);
    _breakFrom = const TimeOfDay(hour: 12, minute: 0);
    _breakTo = const TimeOfDay(hour: 12, minute: 30);
    // Ein kurzer Tag endet vor 12:30 – dann ohne Pause beginnen.
    if (end <= 12 * 60 + 30) _withBreak = false;
  }

  int _min(TimeOfDay t) => t.hour * 60 + t.minute;

  BulkTimes get _times => BulkTimes(
        from: _min(_from),
        to: _min(_to),
        breakFrom: _withBreak ? _min(_breakFrom) : null,
        breakTo: _withBreak ? _min(_breakTo) : null,
      );

  void _edit(VoidCallback change) => setState(() {
        _error = null;
        change();
      });

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(
      context: context,
      initialDateRange: _range,
      firstDate: DateTime(2000),
      lastDate: dayOf(DateTime.now()),
      helpText: 'Zeitraum',
      saveText: 'Übernehmen',
    );
    if (r == null) return;
    _edit(() => _range = DateTimeRange(start: dayOf(r.start), end: dayOf(r.end)));
  }

  Future<void> _pickTime(
      String help, TimeOfDay initial, void Function(TimeOfDay) set) async {
    final t = await showTimePicker(
        context: context, initialTime: initial, helpText: help);
    if (t == null) return;
    _edit(() => set(t));
  }

  BulkPlan _planFor(AppState state, BulkTimes times) {
    final data = state.data;
    final key = (
      _range,
      times.from,
      times.to,
      times.breakFrom,
      times.breakTo,
      _onlyWorkdays,
      data.sessions.length,
      data.absences.length,
      // Heute kommt erst dazu, wenn das Arbeitsende erreicht ist.
      DateTime(state.now.year, state.now.month, state.now.day,
          state.now.hour, state.now.minute),
    );
    final cached = _plan;
    if (cached != null && key == _planKey) return cached;
    _planKey = key;
    return _plan = planBulkEntry(state.calc, _range.start, _range.end, times,
        onlyWorkdays: _onlyWorkdays);
  }

  Future<void> _save(List<DateTime> expected) async {
    final days = expected.length;
    if (_saving) return;
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await state.addBulk(_range.start, _range.end, _times,
        onlyWorkdays: _onlyWorkdays, expected: expected);
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }
    Navigator.pop(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(days == 1
              ? 'Ein Tag nacherfasst.'
              : '$days Tage nacherfasst.')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.outline;
    final state = context.watch<AppState>();
    final times = _times;
    final invalid =
        times.validate() ?? validateBulkRange(_range.start, _range.end);
    final plan = invalid != null ? null : _planFor(state, times);
    final error = _error ?? invalid;
    final days = plan?.days.length ?? 0;
    final oneDay = _range.start == _range.end;

    return Padding(
      // Über der Bildschirmtastatur bleiben.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Mehrere Tage nacherfassen',
                style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Eingetragen wird an jedem Tag des Zeitraums, an dem noch '
              'nichts erfasst ist.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 12),
            TimeField(
              label: 'Zeitraum',
              value: oneDay
                  ? formatDate(_range.start)
                  : '${formatBulkDay(_range.start)} – ${formatDate(_range.end)}',
              small: true,
              onTap: _pickRange,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                    child: TimeField(
                        label: 'Arbeit von',
                        value: _from.format(context),
                        onTap: () => _pickTime(
                            'Arbeit von', _from, (t) => _from = t))),
                const SizedBox(width: 12),
                Expanded(
                    child: TimeField(
                        label: 'Arbeit bis',
                        value: _to.format(context),
                        onTap: () =>
                            _pickTime('Arbeit bis', _to, (t) => _to = t))),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Mit Pause'),
              value: _withBreak,
              onChanged: (v) => _edit(() => _withBreak = v),
            ),
            if (_withBreak)
              Row(
                children: [
                  Expanded(
                      child: TimeField(
                          label: 'Pause von',
                          value: _breakFrom.format(context),
                          onTap: () => _pickTime('Pause von', _breakFrom,
                              (t) => _breakFrom = t))),
                  const SizedBox(width: 12),
                  Expanded(
                      child: TimeField(
                          label: 'Pause bis',
                          value: _breakTo.format(context),
                          onTap: () => _pickTime(
                              'Pause bis', _breakTo, (t) => _breakTo = t))),
                ],
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Nur Arbeitstage'),
              subtitle: const Text(
                  'Freie Tage, Feiertage und Abwesenheiten auslassen'),
              value: _onlyWorkdays,
              onChanged: (v) => _edit(() => _onlyWorkdays = v),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error,
                    style: TextStyle(color: theme.colorScheme.error)),
              ),
            if (plan != null) ...[
              const Divider(height: 24),
              Text(
                days == 0
                    ? 'In diesem Zeitraum gibt es keinen Tag zum Erfassen.'
                    : '${days == 1 ? 'Ein Tag' : '$days Tage'} mit je '
                        '${formatDuration(times.worked)} h – zusammen '
                        '${formatDuration(times.worked * days)} h',
                style: theme.textTheme.titleSmall,
              ),
              if (days > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(plan.days.map(formatBulkDay).join(' · ')),
                ),
              if (plan.skipped.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Ausgelassen: ${summarizeSkipped(plan.skipped)}',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
            ],
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Abbrechen')),
                FilledButton(
                    onPressed:
                        _saving || days == 0 ? null : () => _save(plan!.days),
                    child: Text(days <= 1
                        ? 'Tag erfassen'
                        : '$days Tage erfassen')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
