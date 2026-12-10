import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import 'break_editor.dart';
import 'project_picker.dart';
import 'time_field.dart';

/// Blatt zum Nacherfassen oder Bearbeiten einer Arbeitszeit – im selben
/// Aufbau wie die Blätter für Pausen ([showBreakEditor]) und mehrere Tage:
/// Titel mit Tag, Zeitfelder, weitere Angaben, unten die Knöpfe.
Future<void> showSessionEditor(
  BuildContext context, {
  WorkSession? session,
  DateTime? day,
}) {
  final state = context.read<AppState>();
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => ChangeNotifierProvider.value(
      value: state,
      child: _SessionEditor(session: session, day: day),
    ),
  );
}

class _SessionEditor extends StatefulWidget {
  const _SessionEditor({this.session, this.day});

  final WorkSession? session;
  final DateTime? day;

  @override
  State<_SessionEditor> createState() => _SessionEditorState();
}

class _SessionEditorState extends State<_SessionEditor> {
  late DateTime _day;
  late TimeOfDay _start;
  TimeOfDay? _end;
  late bool _running;
  late final TextEditingController _note;
  String? _error;
  bool _saving = false;
  final String _newId = newId();

  /// Gewähltes Projekt (`null` = Standardprojekt).
  String? _projectId;

  /// Wurde das Projekt hier geändert? Sonst bleibt die Buchung, wie sie ist –
  /// auch auf ein gelöschtes Projekt oder bei ausgeschalteten Projekten.
  bool _projectChanged = false;

  bool get _isEdit => widget.session != null;

  /// Angezeigtes Projekt: das gewählte bzw. gebuchte – bei einer neuen
  /// Arbeitszeit ohne Auswahl das Standardprojekt des Wochentags.
  String _shownProject(AppData data) =>
      data.projectById(_projectChanged || _isEdit
              ? _projectId
              : data.dayProjectId(_day))
          ?.id ??
      defaultProjectValue;

  @override
  void initState() {
    super.initState();
    final s = widget.session;
    if (s != null) {
      _day = dayOf(s.start);
      _start = TimeOfDay.fromDateTime(s.start);
      _end = s.end == null ? null : TimeOfDay.fromDateTime(s.end!);
      _running = s.isRunning;
    } else {
      _day = dayOf(widget.day ?? DateTime.now());
      _start = const TimeOfDay(hour: 8, minute: 0);
      _end = const TimeOfDay(hour: 16, minute: 0);
      _running = false;
    }
    _projectId = s?.projectId;
    _note = TextEditingController(text: s?.note ?? '');
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  DateTime _combine(DateTime day, TimeOfDay t) =>
      DateTime(day.year, day.month, day.day, t.hour, t.minute);

  Future<void> _pickDay() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (d != null) setState(() => _day = d);
  }

  Future<void> _pickStart() async {
    final t = await showTimePicker(
        context: context, initialTime: _start, helpText: 'Arbeit von');
    if (t != null) setState(() => _start = t);
  }

  Future<void> _pickEnd() async {
    final t = await showTimePicker(
        context: context,
        initialTime: _end ?? TimeOfDay.now(),
        helpText: 'Arbeit bis');
    if (t != null) setState(() => _end = t);
  }

  /// Ende vor Beginn → über Mitternacht gearbeitet (Ende am Folgetag).
  bool get _overnight =>
      !_running &&
      _end != null &&
      (_end!.hour * 60 + _end!.minute) < (_start.hour * 60 + _start.minute);

  /// Uhrzeit aus dem Editor; unverändert übernommene Zeiten behalten ihre
  /// Sekunden (sonst würde schon das Bearbeiten der Notiz sie abschneiden).
  DateTime _time(DateTime day, TimeOfDay t, DateTime? original) {
    final d = _combine(day, t);
    if (original != null &&
        d == DateTime(original.year, original.month, original.day,
            original.hour, original.minute)) {
      return original;
    }
    return d;
  }

  Future<void> _save() async {
    if (_saving) return;
    final state = context.read<AppState>();
    final original = widget.session;
    final start = _time(_day, _start, original?.start);
    DateTime? end;
    if (!_running) {
      if (_end == null) {
        setState(() => _error = 'Bitte ein Ende angeben.');
        return;
      }
      final endDay = _overnight
          ? DateTime(_day.year, _day.month, _day.day + 1)
          : _day;
      end = _time(endDay, _end!, original?.end);
      if (_overnight && end.difference(start) > maxOvernight) {
        setState(() => _error = 'Ende liegt vor dem Beginn.');
        return;
      }
    }
    final note = _note.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await state.upsertSession(
      WorkSession(
        // Einmal vergeben: Ein zweiter Klick legt keinen zweiten Eintrag an.
        id: original?.id ?? _newId,
        start: start,
        end: end,
        note: note.isEmpty ? null : note,
        projectId: _projectChanged
            ? _projectId
            : original != null
                ? original.projectId
                // Neu: Standardprojekt des Wochentags.
                : state.data.dayProjectId(_day),
      ),
      original: original?.copy(),
    );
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

  Future<void> _delete() async {
    final state = context.read<AppState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Arbeitszeit löschen?'),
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
    if (ok == true) {
      await state.deleteSession(widget.session!.id);
      if (mounted) Navigator.pop(context);
    }
  }

  /// Zum Nacherfassen einer Pause in dieser Arbeitszeit wechseln (wie sie
  /// gespeichert ist – Änderungen im Dialog werden nicht übernommen).
  void _addBreak() {
    final navigator = Navigator.of(context);
    navigator.pop();
    showBreakEditor(navigator.context, session: widget.session!.copy());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isToday = _day == dayOf(DateTime.now());
    final data = context.watch<AppState>().data;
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
                Text(
                    _isEdit
                        ? 'Arbeitszeit bearbeiten'
                        : 'Arbeitszeit nacherfassen',
                    style: theme.textTheme.titleLarge),
                TextButton.icon(
                  onPressed: _pickDay,
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(formatDate(_day)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                    child: TimeField(
                        label: 'Von',
                        value: _start.format(context),
                        onTap: _pickStart)),
                const SizedBox(width: 12),
                Expanded(
                    child: TimeField(
                        label: 'Bis',
                        value: _running ? 'läuft' : _end?.format(context),
                        onTap: _running ? null : _pickEnd)),
              ],
            ),
            if (_overnight)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Das Ende liegt am nächsten Tag.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline)),
              ),
            if (isToday || _running)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Läuft noch'),
                value: _running,
                onChanged: (v) => setState(() => _running = v),
              )
            else
              const SizedBox(height: 12),
            if (data.settings.projectBooking)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: DropdownButtonFormField<String>(
                  // Neu aufbauen, wenn mit dem Tag der Vorschlag wechselt.
                  key: ValueKey(_shownProject(data)),
                  initialValue: _shownProject(data),
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Projekt',
                    icon: Icon(Icons.folder_outlined),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: defaultProjectValue,
                      child: Text(data.projectName(null),
                          overflow: TextOverflow.ellipsis),
                    ),
                    for (final p in data.projects)
                      DropdownMenuItem(
                        value: p.id,
                        child: Text(p.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _projectId = v == defaultProjectValue ? null : v;
                    _projectChanged = true;
                  }),
                ),
              ),
            TextField(
              controller: _note,
              // Lange Notizen passen nicht mehr in einen Sync-Datensatz.
              maxLength: maxNoteLength,
              decoration: const InputDecoration(labelText: 'Notiz (optional)'),
            ),
            if (_isEdit)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _saving ? null : _addBreak,
                  icon: const Icon(Icons.coffee_outlined),
                  label: const Text('Pause eintragen'),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!,
                    style: TextStyle(color: theme.colorScheme.error)),
              ),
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
                    child: const Text('Speichern')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
