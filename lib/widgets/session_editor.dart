import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import '../session_split.dart';
import 'break_editor.dart';
import 'project_color.dart';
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

  /// Weitere Abschnitte, wenn die Arbeitszeit auf mehrere Projekte
  /// aufgeteilt wird (siehe [splitSession]); leer = nicht aufgeteilt.
  final List<SplitCut> _cuts = [];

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
    if (t != null) {
      setState(() {
        _start = t;
        _sortCuts();
      });
    }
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

  int _minutes(TimeOfDay t) => t.hour * 60 + t.minute;

  TimeOfDay _timeOf(int minute) =>
      TimeOfDay(hour: minute ~/ 60, minute: minute % 60);

  /// Minuten ab dem Beginn bis zur Uhrzeit [minute] – über Mitternacht
  /// weitergezählt, damit sich Abschnitte zeitlich sortieren lassen.
  int _sinceStart(int minute) => (minute - _minutes(_start)) % (24 * 60);

  /// Projekt, auf das der erste Abschnitt gebucht wird.
  String? _firstProjectId(AppData data) => _projectChanged
      ? _projectId
      : _isEdit
          ? widget.session!.projectId
          : data.dayProjectId(_day);

  /// Abschnitte zeitlich ordnen – nach jeder Änderung von Beginn oder
  /// Abschnitt, denn die Reihenfolge hängt am Beginn (über Mitternacht).
  void _sortCuts() => _cuts.sort(
      (a, b) => _sinceStart(a.minute).compareTo(_sinceStart(b.minute)));

  /// Neuer Abschnitt in der Mitte des letzten, auf 15 Minuten gerundet, im
  /// Projekt des letzten Abschnitts – die Uhrzeit wählt man danach. Ist der
  /// letzte Abschnitt zu kurz zum Teilen, gibt es stattdessen einen Hinweis.
  void _addCut(AppData data) {
    _sortCuts();
    final from = _cuts.isEmpty
        ? 0
        : _sinceStart(_cuts.last.minute);
    final until = _running || _end == null
        ? _sinceStart(_minutes(TimeOfDay.now()))
        : _sinceStart(_minutes(_end!));
    if (until - from < 2) {
      setState(() => _error = _cuts.isEmpty
          ? 'Die Arbeitszeit ist zu kurz zum Aufteilen.'
          : 'Der letzte Abschnitt ist zu kurz zum Aufteilen.');
      return;
    }
    final mid = (from + until) ~/ 2;
    // Auf eine volle Viertelstunde der Uhr runden, solange sie noch im
    // Abschnitt liegt.
    final clock = _minutes(_start) + mid;
    final rounded = (clock / 15).round() * 15 - _minutes(_start);
    final offset = rounded > from && rounded < until ? rounded : mid;
    setState(() {
      _error = null;
      _cuts.add(SplitCut(
          id: newId(),
          minute: (_minutes(_start) + offset) % (24 * 60),
          projectId: _cuts.isEmpty ? _firstProjectId(data) : _cuts.last.projectId,
        ));
    });
  }

  Future<void> _pickCut(SplitCut cut) async {
    final t = await showTimePicker(
        context: context,
        initialTime: _timeOf(cut.minute),
        helpText: 'Abschnitt ab');
    if (t == null) return;
    setState(() {
      cut.minute = _minutes(t);
      _sortCuts();
    });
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
    final session = WorkSession(
      // Einmal vergeben: Ein zweiter Klick legt keinen zweiten Eintrag an.
      id: original?.id ?? _newId,
      start: start,
      end: end,
      note: note.isEmpty ? null : note,
      // Neu ohne Auswahl: Standardprojekt des Wochentags.
      projectId: _firstProjectId(state.data),
    );
    var parts = [session];
    if (_cuts.isNotEmpty && state.data.settings.projectBooking) {
      final split = splitSession(session, _cuts, DateTime.now());
      if (split.error != null) {
        setState(() => _error = split.error);
        return;
      }
      parts = split.parts;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await state.upsertSession(
      parts.first,
      original: original?.copy(),
      more: parts.sublist(1),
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

  Widget _projectDropdown(
    AppData data, {
    required Key key,
    required String value,
    required String label,
    required ValueChanged<String?> onChanged,
    Widget? icon,
  }) =>
      DropdownButtonFormField<String>(
        key: key,
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, icon: icon),
        items: [
          DropdownMenuItem(
            value: defaultProjectValue,
            child: ProjectLabel(data: data, id: null),
          ),
          // Archivierte nur, wenn die Arbeitszeit schon darauf gebucht ist.
          for (final p in data.selectableProjects(keep: value))
            DropdownMenuItem(
              value: p.id,
              child: ProjectLabel(data: data, id: p.id, showGroup: true),
            ),
        ],
        onChanged: onChanged,
      );

  /// Projekt der Arbeitszeit und – nach „Aufteilen“ – je weiterem Abschnitt
  /// eine Zeile mit Uhrzeit, ab der er gilt, und Projekt.
  List<Widget> _projectFields(AppData data) {
    final theme = Theme.of(context);
    return [
      _projectDropdown(
        data,
        // Neu aufbauen, wenn mit dem Tag der Vorschlag wechselt.
        key: ValueKey(_shownProject(data)),
        value: _shownProject(data),
        label: _cuts.isEmpty
            ? 'Projekt'
            : 'Projekt ab ${_start.format(context)}',
        icon: const Icon(Icons.folder_outlined),
        onChanged: (v) => setState(() {
          _projectId = v == defaultProjectValue ? null : v;
          _projectChanged = true;
        }),
      ),
      for (final cut in _cuts)
        Padding(
          key: ObjectKey(cut),
          padding: const EdgeInsetsDirectional.only(start: 40, top: 8),
          child: Row(
            children: [
              SizedBox(
                width: 96,
                child: TimeField(
                  label: 'Ab',
                  value: _timeOf(cut.minute).format(context),
                  small: true,
                  onTap: () => _pickCut(cut),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _projectDropdown(
                  data,
                  key: ValueKey('cut-${cut.id}'),
                  value: data.projectById(cut.projectId)?.id ??
                      defaultProjectValue,
                  label: 'Projekt',
                  onChanged: (v) => setState(() =>
                      cut.projectId = v == defaultProjectValue ? null : v),
                ),
              ),
              IconButton(
                tooltip: 'Abschnitt entfernen',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _cuts.remove(cut)),
              ),
            ],
          ),
        ),
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 28, bottom: 8),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: () => _addCut(data),
              icon: const Icon(Icons.call_split),
              label: Text(_cuts.isEmpty ? 'Aufteilen' : 'Weiterer Abschnitt'),
            ),
            if (_cuts.isNotEmpty)
              Text('ohne Pause dazwischen',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline)),
          ],
        ),
      ),
    ];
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
            if (data.settings.projectBooking) ..._projectFields(data),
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
