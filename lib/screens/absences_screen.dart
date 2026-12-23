import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../absence_sort.dart';
import '../app_state.dart';
import '../click_cursor.dart';
import '../format.dart';
import '../models.dart';
import '../school_holidays.dart';
import 'vacation_account_screen.dart';
import 'vacation_planner_screen.dart';
import '../widgets/time_field.dart';
import '../widgets/absence_year_view.dart';
import '../widgets/ics_export_dialog.dart';

IconData absenceIcon(AbsenceType t) => switch (t) {
  AbsenceType.sick => Icons.sick_outlined,
  AbsenceType.vacation => Icons.beach_access_outlined,
  AbsenceType.other => Icons.event_busy_outlined,
  AbsenceType.overtime => Icons.timelapse_outlined,
  AbsenceType.holiday => Icons.celebration_outlined,
  AbsenceType.closure => Icons.school_outlined,
};

class AbsencesScreen extends StatelessWidget {
  const AbsencesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    // Jahresansicht statt Liste (auf dem Gerät gespeichert).
    final yearView = state.absenceYearView;
    final calc = state.calc;
    final year = state.now.year;
    final sort = state.absenceSort;
    // Feiertage des laufenden und des nächsten Jahres automatisch anzeigen.
    final absences = sortAbsences([
      ...state.data.absences,
      ...state.data.closures,
      // Weihnachtsferien reichen ins nächste Jahr: nur einmal zeigen.
      ...{...calc.schoolHolidaysIn(year), ...calc.schoolHolidaysIn(year + 1)},
      ...calc.holidaysIn(year),
      ...calc.holidaysIn(year + 1),
      ...calc.halfHolidaysIn(year),
      ...calc.halfHolidaysIn(year + 1),
    ], sort, workdays: (a) => calc.workdaysOf(a).toDouble());
    final federalState = state.data.settings.federalState;
    final schoolState = state.data.settings.schoolHolidayState;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Abwesenheiten'),
        // Urlaubsvorschlag und Menü in einer eigenen Zeile – neben dem
        // Umschalter schnitten sie auf dem Handy den Titel ab.
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(44),
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                const SizedBox(width: 8),
                // Nimmt den Platz neben dem Menü; bei großer Schrift
                // wird der Text gekürzt statt überzulaufen.
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Tooltip(
                          message: 'Urlaubskonto',
                          child: TextButton.icon(
                            icon: const Icon(Icons.savings_outlined),
                            label: const Text('Urlaubskonto',
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                    builder: (_) =>
                                        const VacationAccountScreen())),
                          ),
                        ),
                      ),
                      Flexible(
                        child: Tooltip(
                          message: 'Urlaub vorschlagen',
                          child: TextButton.icon(
                            icon: const Icon(Icons.lightbulb_outline),
                            // Kurz: Neben „Urlaubskonto“ wären sonst beide
                            // auf schmalen Handys nur noch „Urlau…“.
                            label: const Text('Vorschlagen',
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                    builder: (_) =>
                                        const VacationPlannerScreen())),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Sortierung und Export in einem Menü: Für zwei Knöpfe ist
                // auf schmalen Handys kein Platz.
                PopupMenuButton<VoidCallback>(
                  tooltip: 'Mehr',
                  onSelected: (action) => action(),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: () => exportAbsencesAsIcs(context),
                      enabled: state.data.absences.isNotEmpty ||
                          state.data.closures.isNotEmpty,
                      child: const Text('Als Kalenderdatei exportieren'),
                    ),
                    if (!yearView) ...[
                      const PopupMenuDivider(),
                      for (final v in AbsenceSort.values)
                        CheckedPopupMenuItem(
                          value: () => state.setAbsenceSort(v),
                          checked: v == sort,
                          child: Text(v.label),
                        ),
                    ],
                  ],
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.view_list_outlined),
                  tooltip: 'Liste',
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.calendar_view_month),
                  tooltip: 'Jahresansicht',
                ),
              ],
              selected: {yearView},
              onSelectionChanged: (s) =>
                  state.setAbsenceYearView(s.first),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        // Eigene Kennung: Die Reiter liegen gemeinsam in einer Route, und zwei
        // Knöpfe mit der Standard-Kennung vertragen keinen Seitenwechsel.
        heroTag: 'absences-fab',
        onPressed: () => showAbsenceEditor(context),
        icon: const Icon(Icons.add),
        label: const Text('Abwesenheit'),
      ),
      body: yearView
          ? const AbsenceYearView()
          : absences.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Noch keine Abwesenheiten.\n\nKrank, Urlaub oder andere '
                  'Abwesenheiten zählen an Arbeitstagen wie ein voll '
                  'gearbeiteter Tag. Beim Überstundenabbau geht dagegen '
                  'das Soll vom Stundenkonto ab.\n\nFeiertage werden automatisch '
                  'eingetragen, wenn in den Einstellungen ein Bundesland '
                  'gewählt ist.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 88),
              itemCount: absences.length,
              itemBuilder: (context, i) {
                final a = absences[i];
                final range = a.from == a.to
                    ? formatDate(a.from)
                    : '${formatDateShort(a.from)} – ${formatDateShort(a.to)}';
                // Arbeitstage ohne Feiertage (z. B. verbrauchte Urlaubstage).
                final n = calc.workdaysOf(a);
                if (a.isHoliday) {
                  return ListTile(
                    leading: Icon(
                      absenceIcon(a.type),
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: Text(a.label),
                    subtitle: Text(
                      '$range · '
                      '${a.half ? 'Halber Feiertag' : a.id.startsWith('holiday-') ? 'Feiertag ${federalState?.label ?? ''}' : 'Ganzer Tag frei'}'
                      '${n == 0 ? ' · kein Arbeitstag' : ''}',
                    ),
                  );
                }
                if (a.id.startsWith(schoolHolidayIdPrefix)) {
                  // Aus der mitgelieferten Tabelle – nicht zu bearbeiten.
                  return ListTile(
                    leading: Icon(
                      absenceIcon(a.type),
                      color: absenceColor(
                          Theme.of(context).colorScheme, a.type),
                    ),
                    title: Text(a.label),
                    subtitle: Text(
                      '$range · Schulferien ${schoolState?.label ?? ''}',
                    ),
                  );
                }
                if (a.isClosure) {
                  return ListTile(
                    leading: Icon(
                      absenceIcon(a.type),
                      color: absenceColor(
                          Theme.of(context).colorScheme, a.type),
                    ),
                    title: Text(a.label),
                    subtitle: Text(
                      '$range · ${a.note != null ? '${a.type.label} · ' : ''}'
                      'ohne Wirkung aufs Stundenkonto',
                    ),
                    onTap: () => showAbsenceEditor(context, absence: a),
                  );
                }
                // Überstundenabbau: wie viel vom Konto abgeht.
                final taken =
                    a.isOvertime ? calc.overtimeOf(a) : Duration.zero;
                return ListTile(
                  leading: Icon(
                    absenceIcon(a.type),
                    color: a.isOvertime
                        ? absenceColor(Theme.of(context).colorScheme, a.type)
                        : null,
                  ),
                  title: Text(a.label),
                  subtitle: Text(
                    '$range · ${formatWorkdays(n)}'
                    '${taken > Duration.zero ? ' · ${formatSigned(-taken)} h' : ''}'
                    '${a.note != null ? '\n${a.note}' : ''}',
                  ),
                  isThreeLine: a.note != null,
                  onTap: () => showAbsenceEditor(context, absence: a),
                );
              },
            ),
    );
  }
}

/// Öffnet das Blatt für eine neue oder vorhandene [absence] – im selben
/// Aufbau wie die Blätter für Arbeitszeit und Pause. Eine neue Abwesenheit
/// beginnt mit [range] bzw. dem Tag [day] (sonst heute).
Future<void> showAbsenceEditor(
  BuildContext context, {
  Absence? absence,
  DateTime? day,
  DateTimeRange? range,
}) {
  final state = context.read<AppState>();
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => ChangeNotifierProvider.value(
      value: state,
      child: _AbsenceEditor(absence: absence, day: day, range: range),
    ),
  );
}

class _AbsenceEditor extends StatefulWidget {
  const _AbsenceEditor({this.absence, this.day, this.range});

  final Absence? absence;
  final DateTime? day;
  final DateTimeRange? range;

  @override
  State<_AbsenceEditor> createState() => _AbsenceEditorState();
}

class _AbsenceEditorState extends State<_AbsenceEditor> {
  late AbsenceType _type;
  late DateTimeRange _range;
  late final TextEditingController _note;
  bool _saving = false;

  /// Einmal vergeben: Ein zweiter Klick auf „Speichern“ legt keine zweite
  /// Abwesenheit an.
  late final String _id = widget.absence?.id ?? newId();

  @override
  void initState() {
    super.initState();
    final a = widget.absence;
    _type = a?.type ?? AbsenceType.vacation;
    final d = dayOf(widget.day ?? DateTime.now());
    _range = a != null
        ? DateTimeRange(start: a.from, end: a.to)
        : widget.range ?? DateTimeRange(start: d, end: d);
    _note = TextEditingController(text: a?.note ?? '');
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  static DateTime _latest(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(
      context: context,
      initialDateRange: _range,
      firstDate: _range.start.isBefore(DateTime(2000))
          ? _range.start
          : DateTime(2000),
      lastDate: _latest(
        DateTime.now().add(const Duration(days: 3 * 365)),
        _range.end,
      ),
    );
    if (r != null) setState(() => _range = r);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final note = _note.text.trim();
    await context.read<AppState>().upsertAbsence(
      Absence(
        id: _id,
        type: _type,
        from: _range.start,
        to: _range.end,
        note: note.isEmpty ? null : note,
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final state = context.read<AppState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Abwesenheit löschen?'),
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
    await state.deleteAbsence(widget.absence!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final single = _range.start == _range.end;
    final calc = context.watch<AppState>().calc;
    final draft = Absence(
      id: _id,
      type: _type,
      from: _range.start,
      to: _range.end,
    );
    final closure = _type == AbsenceType.closure;
    final overtime = _type == AbsenceType.overtime;
    final state = context.read<AppState>();
    // Abwesenheiten, die beim Speichern weichen (siehe fitAbsence) –
    // Ferien/Schließzeiten verdrängen nichts.
    final overlapping = closure
        ? const <Absence>[]
        : overlappingAbsences(state.data.absences, draft);
    // Halbe Feiertage im Zeitraum: dort zählt die Abwesenheit nur halb.
    final halfDays = [
      for (
        var d = _range.start;
        !d.isAfter(_range.end);
        d = DateTime(d.year, d.month, d.day + 1)
      )
        if (calc.settingsFor(d).workdays.contains(d.weekday) &&
            calc.halfHolidayFor(d) != null)
          calc.halfHolidayFor(d)!,
    ];
    final theme = Theme.of(context);
    return Padding(
      // Über der Bildschirmtastatur bleiben.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.absence == null
                  ? 'Abwesenheit eintragen'
                  : 'Abwesenheit bearbeiten',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in AbsenceType.selectable)
                  ChoiceChip(
                    mouseCursor: clickCursor,
                    showCheckmark: false,
                    avatar: Icon(absenceIcon(t), size: 18),
                    label: Text(t.label),
                    selected: _type == t,
                    onSelected: (_) => setState(() => _type = t),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TimeField(
              label: single ? 'Tag' : 'Zeitraum',
              value: single
                  ? formatDate(_range.start)
                  : '${formatDateShort(_range.start)} – ${formatDateShort(_range.end)}',
              small: true,
              onTap: _pickRange,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Text(formatWorkdays(calc.workdaysOf(draft)),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline)),
            ),
            if (closure)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                    'Schulferien oder Schließzeit (z. B. der Kita): '
                    'wird im Kalender farbig markiert und hat keine Wirkung '
                    'auf das Stundenkonto. Urlaub und andere Abwesenheiten '
                    'bleiben daneben bestehen.'),
              ),
            if (overtime)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                    'Frei ohne Gutschrift: ${single ? 'An diesem Tag' : 'An diesen Tagen'} '
                    'gilt das normale Soll, die Soll-Stunden werden also vom '
                    'Stundenkonto abgezogen – '
                    '${single ? '' : 'im Zeitraum insgesamt '}'
                    '${formatDuration(calc.overtimeOf(draft))} h, '
                    '${single ? '' : 'jeweils '}sobald der Tag beginnt. Arbeit an '
                    '${single ? 'dem Tag' : 'diesen Tagen'} zählt normal.'
                    // Nur bei neuen Einträgen in der Zukunft: Sonst steckt
                    // der Abbau schon (teilweise) im Stand.
                    '${widget.absence == null && _range.start.isAfter(dayOf(state.now)) ? '\nStundenkonto jetzt ${formatSigned(state.balance)} h, '
                        'danach ${formatSigned(state.balance - calc.overtimeOf(draft))} h' : ''}'),
              ),
            if (halfDays.isNotEmpty && !closure)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(absenceIcon(AbsenceType.holiday)),
                title: Text(halfDays.map((h) => h.label).join(', ')),
                subtitle: Text(
                  halfDays.length == 1 && single
                      ? 'Halber Feiertag – nur ein halber Tag ${_type.label}'
                      : 'Halbe Feiertage – zählen nur als halber Tag',
                ),
              ),
            for (final o in overlapping)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(absenceIcon(o.type)),
                title: Text('${o.label} '
                    '${o.from == o.to ? formatDateShort(o.from) : '${formatDateShort(o.from)} – ${formatDateShort(o.to)}'}'),
                subtitle: Text(!o.from.isBefore(draft.from) &&
                        !o.to.isAfter(draft.to)
                    ? 'Wird ersetzt'
                    : o.from.isBefore(draft.from) && o.to.isAfter(draft.to)
                        ? 'Wird aufgeteilt'
                        : 'Wird gekürzt'),
              ),
            TextField(
              controller: _note,
              // Lange Notizen passen nicht mehr in einen Sync-Datensatz.
              maxLength: maxNoteLength,
              decoration: InputDecoration(
                labelText: closure ? 'Name (optional)' : 'Notiz (optional)',
                hintText: closure ? 'z. B. Sommerferien, Kita geschlossen' : null,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (widget.absence != null)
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
