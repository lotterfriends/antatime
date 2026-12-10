import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../break_insert.dart';
import '../format.dart';
import '../models.dart';
import 'pause_bar.dart';
import 'time_field.dart';

/// Blatt zum Nacherfassen oder Ändern einer Pause.
///
/// Nacherfassen: Die Arbeitszeiten, in die die Pause fällt, werden getrennt,
/// verkürzt oder entfernt (siehe [insertBreak]). Mit [session] (aus dem
/// Bearbeiten einer Arbeitszeit) ist die Pause in der Mitte dieser
/// Arbeitszeit vorbelegt statt in der längsten des Tages.
///
/// Ändern: Mit [pause] (die Arbeitszeiten davor und danach) lässt sich eine
/// bestehende Pause verschieben, verlängern, kürzen oder löschen.
///
/// Das Ergebnis steht gleich unter der Eingabe und folgt jeder Änderung –
/// gespeichert wird genau das, was dort zu sehen ist.
Future<void> showBreakEditor(
  BuildContext context, {
  DateTime? day,
  WorkSession? session,
  (WorkSession, WorkSession)? pause,
}) {
  final state = context.read<AppState>();
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => ChangeNotifierProvider.value(
      value: state,
      child: _BreakEditor(day: day, session: session, pause: pause),
    ),
  );
}

/// Fragt, ob die Pause zwischen [before] und [after] gelöscht werden soll,
/// und löscht sie dann (siehe [AppState.deletePause]).
Future<void> confirmDeletePause(
    BuildContext context, WorkSession before, WorkSession after) async {
  final state = context.read<AppState>();
  final duration = after.start.difference(before.end!);
  final end = after.isRunning ? 'läuft' : formatTime(after.end!);
  final data = state.data;
  // Verschiedene Projekte: Die Abschnitte bleiben getrennt.
  final split = !data.sameProject(before, after);
  final project = data.settings.projectBooking
      ? ' („${data.projectName(before.projectId)}“)'
      : '';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Pause löschen?'),
      content: Text(
        'Die Pause von ${formatTime(before.end!)} bis '
        '${formatTime(after.start)} (${formatDuration(duration)}) wird '
        'gelöscht und als Arbeitszeit gezählt.\n\n'
        '${split ? 'Sie zählt dann zum Abschnitt davor$project, der bis '
            '${formatTime(after.start)} reicht. Die Abschnitte bleiben '
            'getrennt, weil sie auf verschiedene Projekte gebucht sind.' : 'Die Abschnitte werden zusammengefasst zu '
            '${formatTime(before.start)} – $end.'}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Löschen'),
        ),
      ],
    ),
  );
  if (ok == true) await state.deletePause(before.id, after.id);
}

class _BreakEditor extends StatefulWidget {
  const _BreakEditor({this.day, this.session, this.pause});

  final DateTime? day;
  final WorkSession? session;
  final (WorkSession, WorkSession)? pause;

  @override
  State<_BreakEditor> createState() => _BreakEditorState();
}

class _BreakEditorState extends State<_BreakEditor> {
  late DateTime _day;
  TimeOfDay? _from;
  TimeOfDay? _to;

  /// War die Zeit vorbelegt (längste Arbeitszeit des Tages über 30 Minuten)?
  bool _suggested = false;

  /// Fehler vom Speichern – bis zur nächsten Eingabe.
  String? _error;
  bool _saving = false;

  bool get _isEdit => widget.pause != null;

  @override
  void initState() {
    super.initState();
    final pause = widget.pause;
    if (pause != null) {
      _day = dayOf(pause.$1.end!);
      _from = TimeOfDay.fromDateTime(pause.$1.end!);
      _to = TimeOfDay.fromDateTime(pause.$2.start);
      return;
    }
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

  /// Beginn und Ende der Pause, wie eingegeben. Eine bestehende Pause darf
  /// über Mitternacht reichen: Liegt das Ende nicht nach dem Beginn, ist
  /// der Folgetag gemeint.
  ///
  /// Die Felder kennen nur Stunde und Minute, die Arbeitszeiten auch
  /// Sekunden: Steht in einem Feld noch die Minute der bestehenden Pause,
  /// gilt deren genaue Zeit – sonst kürzte schon bloßes Öffnen und
  /// Speichern beide Grenzen auf die volle Minute.
  (DateTime, DateTime)? get _span {
    if (_from == null || _to == null) return null;
    var from = _combine(_from!);
    var to = _combine(_to!);
    final pause = widget.pause;
    if (pause != null) {
      final origFrom = pause.$1.end!, origTo = pause.$2.start;
      if (_from == TimeOfDay.fromDateTime(origFrom)) from = origFrom;
      if (!to.isAfter(from)) {
        to = DateTime(to.year, to.month, to.day + 1, to.hour, to.minute);
      }
      if (_to == TimeOfDay.fromDateTime(origTo) &&
          origTo.difference(to).abs() < const Duration(minutes: 1)) {
        to = origTo;
      }
    }
    return (from, to);
  }

  /// Bereich, in dem eine bestehende Pause liegen darf (siehe
  /// [validatePauseMove]): nach dem Beginn der Arbeitszeit davor und vor
  /// dem Ende der Arbeitszeit danach. `null` beim Nacherfassen.
  (DateTime, DateTime)? _bounds(List<WorkSession> sessions, DateTime now) {
    final pause = widget.pause;
    if (pause == null) return null;
    final before = sessions.where((s) => s.id == pause.$1.id).firstOrNull;
    final after = sessions.where((s) => s.id == pause.$2.id).firstOrNull;
    if (before == null || after == null) return null;
    const minute = Duration(minutes: 1);
    final end = after.end;
    return (
      before.start.add(minute),
      end == null ? now : end.subtract(minute)
    );
  }

  /// Gewählte Länge – `null`, solange Beginn oder Ende fehlt oder das Ende
  /// nicht nach dem Beginn liegt.
  Duration? get _length {
    final span = _span;
    if (span == null || !span.$2.isAfter(span.$1)) return null;
    return span.$2.difference(span.$1);
  }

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
      helpText: from ? 'Pause von' : 'Pause bis',
    );
    if (t == null) return;
    // Ein neuer Beginn verschiebt die Pause: Die Länge bleibt.
    final length = _length;
    setState(() {
      _error = null;
      _suggested = false;
      if (from) {
        _from = t;
        if (length != null) _setLength(length);
      } else {
        _to = t;
      }
    });
  }

  /// Ende auf [length] nach dem Beginn setzen.
  void _setLength(Duration length) {
    final from = _from;
    if (from == null) return;
    final to = _combine(from).add(length);
    _to = TimeOfDay(hour: to.hour, minute: to.minute);
  }

  /// Prüft die Eingabe gegen die aktuellen Arbeitszeiten: Fehlermeldung
  /// oder die Arbeitszeiten, wie sie mit der Pause wären.
  ({String? error, List<WorkSession>? result}) _check(
      List<WorkSession> sessions, DateTime now) {
    final span = _span;
    if (span == null) return (error: null, result: null);
    final (from, to) = span;
    final pause = widget.pause;
    if (pause == null) {
      final error = validateBreak(from, to, now);
      if (error != null) return (error: error, result: null);
      final result = insertBreak(sessions, from, to);
      return result == null
          ? (error: 'In dieser Zeit liegt keine Arbeitszeit.', result: null)
          : (error: null, result: result);
    }
    final before = sessions.where((s) => s.id == pause.$1.id).firstOrNull;
    final after = sessions.where((s) => s.id == pause.$2.id).firstOrNull;
    if (before == null ||
        after == null ||
        before.end?.isAtSameMomentAs(pause.$1.end!) != true ||
        !after.start.isAtSameMomentAs(pause.$2.start)) {
      return (
        error: 'Die Arbeitszeiten wurden inzwischen geändert.',
        result: null
      );
    }
    final error = validatePauseMove(before, after, from, to, now);
    return error != null
        ? (error: error, result: null)
        : (
            error: null,
            result: movePause(sessions, before.id, after.id, from, to)
          );
  }

  Future<void> _save() async {
    if (_saving) return;
    final state = context.read<AppState>();
    final span = _span;
    if (span == null) {
      setState(() => _error = 'Bitte Beginn und Ende der Pause angeben.');
      return;
    }
    final now = DateTime.now();
    final check = _check(state.data.sessions, now);
    if (check.result == null) return;
    final (from, to) = span;
    final pause = widget.pause;
    if (pause != null &&
        from.isAtSameMomentAs(pause.$1.end!) &&
        to.isAtSameMomentAs(pause.$2.start)) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = pause == null
        ? await state.addBreak(from, to,
            expected: sessionsOn(check.result!, _day, now))
        : await state.movePauseTo(pause.$1.id, pause.$2.id, from, to,
            expectedFrom: pause.$1.end!, expectedTo: pause.$2.start);
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }
    Navigator.pop(context);
  }

  /// Blatt schließen und das Löschen der Pause anbieten.
  void _delete() {
    final navigator = Navigator.of(context);
    final pause = widget.pause!;
    navigator.pop();
    confirmDeletePause(navigator.context, pause.$1, pause.$2);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sessions = context.watch<AppState>().data.sessions;
    final now = DateTime.now();
    final check = _check(sessions, now);
    final error = _error ?? check.error;
    final length = _length;
    return Padding(
      // Über der Bildschirmtastatur bleiben.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Bei großer Schrift untereinander.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(_isEdit ? 'Pause bearbeiten' : 'Pause nacherfassen',
                    style: theme.textTheme.titleLarge),
                TextButton.icon(
                  // Eine bestehende Pause bleibt an ihrem Tag.
                  onPressed: _isEdit ? null : _pickDay,
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(formatDate(_day)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            PauseBar(
              sessions: sessions,
              day: _day,
              now: now,
              pause: _span,
              bounds: _bounds(sessions, now),
              onChanged: (from, to) => setState(() {
                _error = null;
                _suggested = false;
                _from = TimeOfDay.fromDateTime(from);
                _to = TimeOfDay.fromDateTime(to);
              }),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                    child: TimeField(
                        label: 'Von',
                        value: _from?.format(context),
                        onTap: () => _pick(true))),
                const SizedBox(width: 12),
                Expanded(
                    child: TimeField(
                        label: 'Bis',
                        value: _to?.format(context),
                        onTap: () => _pick(false))),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final l in breakLengths)
                  ChoiceChip(
                    label: Text(l.inMinutes < 60
                        ? '${l.inMinutes} min'
                        : '${l.inHours} h'),
                    selected: length == l,
                    onSelected: _from == null
                        ? null
                        : (_) => setState(() {
                              _error = null;
                              _suggested = false;
                              _setLength(l);
                            }),
                  ),
              ],
            ),
            // Immer eine Zeile – sonst spränge der Balken beim ersten Ziehen
            // unter dem Finger weg.
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _suggested
                      ? 'Vorschlag: ${formatDuration(defaultBreakLength)} h in der '
                          'Mitte ${_forSession ? 'dieser Arbeitszeit' : 'der längsten Arbeitszeit des Tages'}.'
                      : _isEdit || _span != null
                          ? 'Im Balken ziehen oder die Zeiten antippen.'
                          : '${_forSession ? 'Diese Arbeitszeit ist nicht länger als' : 'An diesem Tag gibt es keine Arbeitszeit über'} '
                          '${defaultBreakLength.inMinutes} Minuten – bitte die Zeit '
                          'selbst angeben.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(error,
                    style: TextStyle(color: theme.colorScheme.error)),
              ),
            if (check.result != null) ...[
              const Divider(height: 32),
              ..._result(context, sessions, check.result!, now),
            ],
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_isEdit)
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
                    child: Text(_isEdit ? 'Speichern' : 'Pause speichern')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Der Tag, wie er mit der Pause aussähe: entfallende Arbeitszeiten, die
  /// neuen Abschnitte mit den Pausen dazwischen und die Arbeitszeit vorher
  /// und nachher.
  List<Widget> _result(BuildContext context, List<WorkSession> current,
      List<WorkSession> result, DateTime now) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.outline;
    final (from, to) = _span!;
    final before = sessionsOn(current, _day, now);
    final after = sessionsOn(result, _day, now);
    final kept = {for (final s in after) s.id};
    final workedBefore = workedOn(before, _day, now);
    final workedAfter = workedOn(after, _day, now);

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

    return [
      for (final s in before)
        if (!kept.contains(s.id))
          line(Icons.work_outline, '${span(s)} (entfällt)',
              formatDuration(s.durationAt(now)),
              color: muted, struck: true),
      if (after.isEmpty)
        Text('Keine Arbeitszeit mehr an diesem Tag.',
            style: TextStyle(color: muted)),
      for (var i = 0; i < after.length; i++) ...[
        if (i > 0 &&
            after[i - 1].end != null &&
            after[i].start.difference(after[i - 1].end!) >= minBreak)
          line(
            Icons.coffee_outlined,
            'Pause ${formatTime(after[i - 1].end!)} – '
                '${formatTime(after[i].start)}',
            formatDuration(after[i].start.difference(after[i - 1].end!)),
            // Die Pause, um die es geht, hervorheben.
            color: after[i - 1].end!.isAtSameMomentAs(from) &&
                    after[i].start.isAtSameMomentAs(to)
                ? theme.colorScheme.primary
                : muted,
          ),
        line(Icons.work_outline, span(after[i]),
            formatDuration(after[i].durationAt(now))),
      ],
      const SizedBox(height: 12),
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
