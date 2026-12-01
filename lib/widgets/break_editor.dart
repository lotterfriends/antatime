import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../break_insert.dart';
import '../format.dart';
import '../models.dart';

/// Dialog zum Nacherfassen einer Pause: Die Arbeitszeiten, in die sie fällt,
/// werden getrennt, verkürzt oder entfernt (siehe [insertBreak]). Vor dem
/// Speichern zeigt der Dialog das Ergebnis und lässt es bestätigen.
///
/// Mit [session] (aus dem Bearbeiten einer Arbeitszeit) ist die Pause in
/// der Mitte dieser Arbeitszeit vorbelegt statt in der längsten des Tages.
Future<void> showBreakEditor(
  BuildContext context, {
  DateTime? day,
  WorkSession? session,
}) {
  return showDialog(
    context: context,
    builder: (_) => ChangeNotifierProvider.value(
      value: context.read<AppState>(),
      child: _BreakEditor(day: day, session: session),
    ),
  );
}

class _BreakEditor extends StatefulWidget {
  const _BreakEditor({this.day, this.session});

  final DateTime? day;
  final WorkSession? session;

  @override
  State<_BreakEditor> createState() => _BreakEditorState();
}

class _BreakEditorState extends State<_BreakEditor> {
  late DateTime _day;
  TimeOfDay? _from;
  TimeOfDay? _to;

  /// War die Zeit vorbelegt (längste Arbeitszeit des Tages über 30 Minuten)?
  bool _suggested = false;
  String? _error;
  bool _saving = false;

  /// Arbeitszeiten des Tages vor und nach der Pause – gesetzt, sobald die
  /// Vorschau gezeigt wird.
  ({
    DateTime from,
    DateTime to,
    DateTime now,
    List<WorkSession> before,
    List<WorkSession> after,
  })? _preview;

  @override
  void initState() {
    super.initState();
    _day = dayOf(widget.session?.start ?? widget.day ?? DateTime.now());
    _suggest();
  }

  /// Gilt der Vorschlag der übergebenen Arbeitszeit (solange ihr Tag
  /// gewählt ist)?
  bool get _forSession =>
      widget.session != null && _day == dayOf(widget.session!.start);

  /// Zeit für [_day] vorbelegen, falls möglich.
  void _suggest() {
    final state = context.read<AppState>();
    final d = defaultBreak(
        _forSession ? [widget.session!] : state.data.sessions,
        _day,
        DateTime.now());
    _from = d == null ? null : TimeOfDay.fromDateTime(d.$1);
    _to = d == null ? null : TimeOfDay.fromDateTime(d.$2);
    _suggested = d != null;
  }

  DateTime _combine(TimeOfDay t) =>
      DateTime(_day.year, _day.month, _day.day, t.hour, t.minute);

  Future<void> _pickDay() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (d == null || d == _day) return;
    setState(() {
      _day = d;
      _error = null;
      _suggest();
    });
  }

  Future<void> _pick(bool from) async {
    final t = await showTimePicker(
      context: context,
      initialTime: (from ? _from : _to ?? _from) ?? TimeOfDay.now(),
    );
    if (t == null) return;
    setState(() {
      from ? _from = t : _to = t;
      _error = null;
    });
  }

  /// Eingaben prüfen und die Vorschau zeigen.
  void _next() {
    final state = context.read<AppState>();
    if (_from == null || _to == null) {
      setState(() => _error = 'Bitte Beginn und Ende der Pause angeben.');
      return;
    }
    final from = _combine(_from!), to = _combine(_to!);
    final now = DateTime.now();
    final sessions = state.data.sessions;
    final result = insertBreak(sessions, from, to);
    final error = validateBreak(from, to, now) ??
        (result == null ? 'In dieser Zeit liegt keine Arbeitszeit.' : null);
    setState(() {
      _error = error;
      _preview = error != null
          ? null
          : (
              from: from,
              to: to,
              now: now,
              before: sessionsOn(sessions, _day, now),
              after: sessionsOn(result!, _day, now),
            );
    });
  }

  Future<void> _save() async {
    final p = _preview;
    if (_saving || p == null) return;
    final state = context.read<AppState>();
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await state.addBreak(p.from, p.to, expected: p.after);
    if (!mounted) return;
    if (error != null) {
      // Zurück zur Eingabe: Die Vorschau stimmt nicht mehr.
      setState(() {
        _saving = false;
        _error = error;
        _preview = null;
      });
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final error = _error;
    return AlertDialog(
      title: Text(preview == null ? 'Pause nacherfassen' : 'Ergebnis prüfen'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (preview == null) ..._inputs(context) else ..._result(context),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(error,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: preview == null
          ? [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Abbrechen')),
              FilledButton(onPressed: _next, child: const Text('Weiter')),
            ]
          : [
              TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() => _preview = null),
                  child: const Text('Zurück')),
              FilledButton(
                  onPressed: _saving ? null : _save,
                  child: const Text('Pause speichern')),
            ],
    );
  }

  List<Widget> _inputs(BuildContext context) {
    final theme = Theme.of(context);
    return [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.calendar_today),
        title: const Text('Tag'),
        subtitle: Text(formatDate(_day)),
        onTap: _pickDay,
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.coffee_outlined),
        title: const Text('Pause von'),
        subtitle: Text(_from?.format(context) ?? '–'),
        onTap: () => _pick(true),
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.play_arrow),
        title: const Text('Pause bis'),
        subtitle: Text(_to?.format(context) ?? '–'),
        onTap: () => _pick(false),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          _suggested
              ? 'Vorschlag: ${formatDuration(defaultBreakLength)} h in der '
                  'Mitte ${_forSession ? 'dieser Arbeitszeit' : 'der längsten Arbeitszeit des Tages'}.'
              : '${_forSession ? 'Diese Arbeitszeit ist nicht länger als' : 'An diesem Tag gibt es keine Arbeitszeit über'} '
                  '${defaultBreakLength.inMinutes} Minuten – bitte die Zeit '
                  'selbst angeben.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.outline),
        ),
      ),
    ];
  }

  List<Widget> _result(BuildContext context) {
    final p = _preview!;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.outline;
    final kept = {for (final s in p.after) s.id};
    final workedBefore = workedOn(p.before, _day, p.now);
    final workedAfter = workedOn(p.after, _day, p.now);

    String span(WorkSession s) =>
        '${formatTime(s.start)} – ${s.isRunning ? 'läuft' : formatTime(s.end!)}';

    Widget line(IconData icon, String text, String value,
            {Color? color, bool struck = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    color: color,
                    decoration: struck ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              Text(value, style: TextStyle(color: color)),
            ],
          ),
        );

    Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(text, style: theme.textTheme.titleSmall),
        );

    return [
      Text('${formatDate(_day)}\n'
          'Pause ${formatTime(p.from)} – ${formatTime(p.to)} '
          '(${formatDuration(p.to.difference(p.from))} h)'),
      heading('Bisher'),
      for (final s in p.before)
        line(
          Icons.work_outline,
          kept.contains(s.id) ? span(s) : '${span(s)} (entfällt)',
          formatDuration(s.durationAt(p.now)),
          color: kept.contains(s.id) ? null : muted,
          struck: !kept.contains(s.id),
        ),
      heading('Danach'),
      if (p.after.isEmpty)
        Text('Keine Arbeitszeit mehr an diesem Tag.',
            style: TextStyle(color: muted)),
      for (var i = 0; i < p.after.length; i++) ...[
        if (i > 0 &&
            p.after[i - 1].end != null &&
            p.after[i].start.difference(p.after[i - 1].end!) >= minBreak)
          line(
            Icons.coffee_outlined,
            'Pause ${formatTime(p.after[i - 1].end!)} – '
                '${formatTime(p.after[i].start)}',
            formatDuration(p.after[i].start.difference(p.after[i - 1].end!)),
            color: muted,
          ),
        line(Icons.work_outline, span(p.after[i]),
            formatDuration(p.after[i].durationAt(p.now))),
      ],
      const Divider(height: 24),
      // Bei großer Schrift untereinander.
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('Arbeitszeit'),
          Text(
            '${formatDuration(workedBefore)} → ${formatDuration(workedAfter)}',
            style: theme.textTheme.titleMedium,
          ),
        ],
      ),
    ];
  }
}
