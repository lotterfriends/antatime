import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../balance.dart';
import '../format.dart';
import '../models.dart';
import '../vacation_account.dart';
import '../vacation_planner.dart';
import 'vacation_account_screen.dart';
import '../widgets/absence_year_view.dart';
import '../widgets/value_tile.dart' show SettingSwitchTile;

String _days(double n, String one, String many) =>
    '${formatHoursNumber(n)} ${n == 1 ? one : many}';

String _vacationDays(double n) => _days(n, 'Urlaubstag', 'Urlaubstage');

/// Zeitraum in Kurzform: „Fr., 1. – So., 10. Jan.“, über den Monatswechsel
/// „Sa., 30. Jan. – Di., 2. Feb.“. Das Jahr steht nur bei Tagen außerhalb von
/// [year].
String _range(DateTime from, DateTime to, int year) {
  String day(DateTime d, {bool month = true}) => DateFormat(
          'EE, d.${month ? ' MMM' : ''}${month && d.year != year ? ' y' : ''}',
          'de_DE')
      .format(d);
  if (from == to) return day(from);
  final sameMonth = from.year == to.year && from.month == to.month;
  return '${day(from, month: !sameMonth)} – ${day(to)}';
}

/// Die Tage, die als Urlaub einzutragen sind, z. B. „07.05.“ oder
/// „03.05. – 05.05.“.
String _taken(VacationSuggestion s) {
  String day(DateTime d) => formatDateShort(d).substring(0, 6);
  return [
    for (final r in s.ranges)
      r.from == r.to ? day(r.from) : '${day(r.from)} – ${day(r.to)}',
  ].join(', ');
}

/// Schlägt vor, wie sich die noch offenen Urlaubstage eines Jahres am besten
/// an Feiertage, Schulferien und Schließzeiten legen lassen (siehe
/// [suggestVacation]), und trägt Vorschläge auf Wunsch als Urlaub ein.
class VacationPlannerScreen extends StatefulWidget {
  const VacationPlannerScreen({super.key});

  @override
  State<VacationPlannerScreen> createState() => _VacationPlannerScreenState();
}

class _VacationPlannerScreenState extends State<VacationPlannerScreen> {
  /// 0 = laufendes Jahr, 1 = nächstes.
  int _yearOffset = 0;
  double _maxBlock = 10;
  bool _preferClosures = true;

  /// Zuletzt berechneter Stand samt dem, wovon er abhängt – die Seite baut
  /// sich bei laufender Zeiterfassung jede Sekunde neu auf, gerechnet wird
  /// nur, wenn sich daran etwas geändert hat.
  List<Object?>? _key;
  late double _planned;

  /// Resturlaub des Jahres laut Urlaubskonto (ohne verfallenden Übertrag).
  late double _rest;

  /// Übertrag, der nach [_expiry] verfällt, wenn er nicht vorher genommen
  /// wird.
  late double _expiring;
  DateTime? _expiry;
  late bool _hasClosures;
  late VacationPlan _plan;

  Future<void> _enter(AppState state, VacationSuggestion s) async {
    for (final r in s.ranges) {
      await state.upsertAbsence(Absence(
        id: newId(),
        type: AbsenceType.vacation,
        from: r.from,
        to: r.to,
      ));
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text('${_vacationDays(s.vacationDays)} eingetragen')));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final calc = state.calc;
    final today = dayOf(state.now);
    final year = today.year + _yearOffset;
    final key = [
      state.data,
      state.data.absences.length,
      state.data.closures.length,
      today,
      year,
      state.data.settings.vacationEntitlement.toString(),
      state.data.settings.vacationCarryOver.toString(),
      state.data.settings.vacationExpiry,
      _maxBlock,
      _preferClosures,
    ];
    final old = _key;
    if (old == null ||
        !identical(old[0], key[0]) ||
        !listEquals(old.sublist(1), key.sublist(1))) {
      _key = key;
      _planned = plannedVacationDays(calc, year);
      final account = vacationAccount(calc, year, today);
      _rest = account?.rest ??
          state.data.settings.vacationDaysIn(year) - _planned;
      // Übertrag, der noch verfallen kann: bis zum Stichtag vorschlagen.
      _expiring = account != null && !account.expired ? account.forfeited : 0;
      _expiry = account?.expiry;
      _hasClosures = calc.schoolHolidaysIn(year).isNotEmpty ||
          state.data.closures
              .any((a) => a.from.year <= year && a.to.year >= year);
      _plan = suggestVacation(
        calc,
        year: year,
        budget: _rest.clamp(0.0, 365.0).toDouble(),
        earlyBudget: _expiring,
        earlyUntil: _expiry,
        after: _yearOffset == 0 ? today : null,
        maxBlock: _maxBlock,
        preferClosures: _preferClosures && _hasClosures,
      );
    }
    final planned = _planned, hasClosures = _hasClosures, plan = _plan;
    final open = plan.budget;
    final closureColor =
        absenceColor(theme.colorScheme, AbsenceType.closure);

    return Scaffold(
      appBar: AppBar(title: const Text('Urlaub vorschlagen')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                for (final o in const [0, 1])
                  ButtonSegment(
                      value: o, label: Text('${today.year + o}')),
              ],
              selected: {_yearOffset},
              onSelectionChanged: (s) =>
                  setState(() => _yearOffset = s.first),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.beach_access_outlined),
            title: Text('Resturlaub $year: ${_days(_rest, 'Tag', 'Tage')}'
                '${_expiring > 0 && _expiry != null ? ' + ${_days(_expiring, 'Tag', 'Tage')} bis ${formatDateShort(_expiry!).substring(0, 6)}' : ''}'),
            subtitle: Text('${_days(planned, 'Tag', 'Tage')} eingetragen · '
                '${_days(open, 'Tag', 'Tage')} offen für Vorschläge'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => VacationAccountScreen(year: year))),
          ),
          // Eingeklappt, damit die Vorschläge gleich oben stehen.
          ExpansionTile(
            leading: const Icon(Icons.tune),
            title: const Text('Optionen'),
            subtitle: Text('Höchstens ${formatHoursNumber(_maxBlock)} '
                'Urlaubstage am Stück'
                '${hasClosures && _preferClosures ? ' · Ferien bevorzugt' : ''}',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            shape: const Border(),
            children: [
              _Tile(
                leading: const Icon(Icons.date_range_outlined),
                title: const Text('Höchstens am Stück'),
                subtitle: const Text('Urlaubstage je Urlaub'),
                trailing: SegmentedButton<double>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 5, label: Text('5')),
                    ButtonSegment(value: 10, label: Text('10')),
                    ButtonSegment(value: 15, label: Text('15')),
                  ],
                  selected: {_maxBlock},
                  onSelectionChanged: (s) => setState(() => _maxBlock = s.first),
                ),
              ),
              if (hasClosures)
                SettingSwitchTile(
                  secondary: Icon(Icons.school_outlined, color: closureColor),
                  title: const Text('Ferien und Schließzeiten bevorzugen'),
                  subtitle: const Text('Urlaubstage darin zählen doppelt'),
                  value: _preferClosures,
                  onChanged: (v) => setState(() => _preferClosures = v),
                ),
            ],
          ),
          const Divider(),
          if (plan.suggestions.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                open == 0
                    ? 'Alle Urlaubstage für $year sind eingetragen.'
                    : 'Kein Vorschlag für $year: Es gibt keine Feiertage'
                        '${hasClosures ? '' : ', Ferien oder Schließzeiten'} '
                        'mehr, an die sich Urlaub legen ließe.'
                        '${state.data.settings.federalState == null ? '\n\nFür Feiertage in den Einstellungen ein Bundesland wählen.' : ''}',
                textAlign: TextAlign.center,
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_vacationDays(plan.used)} ergeben ${plan.freeDays} '
                    'freie Tage',
                    style: theme.textTheme.titleMedium,
                  ),
                  if (plan.unused > 0)
                    Text(
                      '${_days(plan.unused, 'Tag bleibt', 'Tage bleiben')} '
                      'zur freien Verfügung',
                      style: theme.textTheme.bodySmall,
                    ),
                  const SizedBox(height: 8),
                  _Legend(extensions: plan.suggestions.any((s) => s.extension)),
                ],
              ),
            ),
            for (final trip in groupTrips(plan.suggestions))
              _TripCard(
                trip: trip,
                year: year,
                calc: calc,
                onEnter: (s) => _enter(state, s),
              ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(
              'Vorgeschlagen werden Urlaubstage, die an Feiertagen'
              '${hasClosures ? ' oder in Ferien und Schließzeiten' : ''} '
              'möglichst viele freie Tage am Stück ergeben. Verlängerungen '
              'stehen beim jeweiligen Urlaub und lassen sich einzeln '
              'eintragen. Schon eingetragene Abwesenheiten bleiben '
              'unberührt.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Zeile mit Bedienelement rechts ([trailing]); auf dem Handy rückt es unter
/// den Text, der sonst in einer schmalen Spalte nach jedem Wort umbräche.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final Widget leading;
  final Widget title;
  final Widget subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth /
                  MediaQuery.textScalerOf(context).scale(1) <
              480;
          return ListTile(
            leading: leading,
            title: title,
            subtitle: !narrow
                ? subtitle
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      subtitle,
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 2),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: trailing,
                        ),
                      ),
                    ],
                  ),
            trailing: narrow ? null : trailing,
          );
        },
      );
}

/// Bedeutung eines Tages im Tagesstreifen eines Urlaubs.
enum _DayKind {
  vacation('Urlaubstag'),
  extension('Verlängerung'),
  holiday('Feiertag'),
  free('schon frei');

  const _DayKind(this.label);
  final String label;

  Color textColor(ColorScheme c) => switch (this) {
        vacation => c.onTertiary,
        extension => c.tertiary,
        holiday => c.onPrimaryContainer,
        free => c.onSurfaceVariant,
      };

  BoxDecoration decoration(ColorScheme c) => BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        color: this == extension ? null : _fill(c),
        // Überall ein Rahmen, damit alle Tage gleich hoch sind.
        border: Border.all(color: _fill(c)),
      );

  Color _fill(ColorScheme c) => switch (this) {
        vacation || extension => c.tertiary,
        holiday => c.primaryContainer,
        free => c.surfaceContainerHighest,
      };
}

class _Legend extends StatelessWidget {
  const _Legend({required this.extensions});

  /// Ob es Verlängerungen gibt, die zu erklären sind.
  final bool extensions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        for (final kind in _DayKind.values)
          if (extensions || kind != _DayKind.extension)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: kind.decoration(theme.colorScheme),
                ),
                const SizedBox(width: 4),
                Text(kind.label, style: theme.textTheme.bodySmall),
              ],
            ),
      ],
    );
  }
}

/// Ein Urlaub mit seinen Verlängerungen: Zeitraum, Tagesstreifen und je
/// Vorschlag die einzutragenden Urlaubstage mit Knopf.
class _TripCard extends StatelessWidget {
  const _TripCard({
    required this.trip,
    required this.year,
    required this.calc,
    required this.onEnter,
  });

  final List<VacationSuggestion> trip;
  final int year;
  final BalanceCalculator calc;
  final ValueChanged<VacationSuggestion> onEnter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final main = trip.where((s) => !s.extension).toList();
    final reasons = {for (final s in trip) ...s.reasons};
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final s in main) _headline(theme, s),
            if (reasons.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(reasons.join(' · '), style: muted),
              ),
            const SizedBox(height: 10),
            // Dieselben Angaben stehen als Text daneben.
            ExcludeSemantics(child: _DayStrip(trip: trip, calc: calc)),
            const SizedBox(height: 4),
            for (final s in trip) ...[
              if (s.extension) const Divider(height: 12),
              _action(theme, muted, s),
            ],
          ],
        ),
      ),
    );
  }

  Widget _headline(ThemeData theme, VacationSuggestion s) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(_range(s.from, s.to, year),
                style: theme.textTheme.titleMedium),
          ),
          const SizedBox(width: 8),
          Text('${s.freeDays} Tage frei',
              style: theme.textTheme.titleMedium
                  ?.copyWith(color: theme.colorScheme.primary)),
        ],
      );

  Widget _action(ThemeData theme, TextStyle? muted, VacationSuggestion s) =>
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (s.extension)
                  Text('Verlängern auf ${s.freeDays} Tage frei',
                      style: theme.textTheme.titleSmall),
                if (s.extension)
                  Text(_range(s.from, s.to, year),
                      style: theme.textTheme.bodyMedium),
                Text(
                  '${s.extension ? '+ ' : ''}${_vacationDays(s.vacationDays)}: '
                  '${_taken(s)}',
                  style: s.extension ? muted : theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (s.extension)
            OutlinedButton(
                onPressed: () => onEnter(s), child: const Text('Eintragen'))
          else
            FilledButton.tonal(
                onPressed: () => onEnter(s), child: const Text('Eintragen')),
        ],
      );
}

/// Alle Tage eines Urlaubs samt Verlängerungen nebeneinander, gefärbt nach
/// [_DayKind]. Wird es für Wochentag und Datum zu eng, bleiben die Farben.
class _DayStrip extends StatelessWidget {
  const _DayStrip({required this.trip, required this.calc});

  final List<VacationSuggestion> trip;
  final BalanceCalculator calc;

  _DayKind _kind(DateTime d) {
    for (final s in trip) {
      for (final r in s.ranges) {
        if (!d.isBefore(r.from) && !d.isAfter(r.to)) {
          return s.extension ? _DayKind.extension : _DayKind.vacation;
        }
      }
    }
    return calc.holidayFor(d) != null ? _DayKind.holiday : _DayKind.free;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final from =
        trip.map((s) => s.from).reduce((a, b) => a.isBefore(b) ? a : b);
    final to = trip.map((s) => s.to).reduce((a, b) => a.isAfter(b) ? a : b);
    final days = [
      for (var d = from;
          !d.isAfter(to);
          d = DateTime(d.year, d.month, d.day + 1))
        d,
    ];
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      final width = (constraints.maxWidth / days.length).clamp(0.0, 36.0);
      final labels = width >= scaler.scale(11) * 1.7;
      return Row(
        children: [
          for (final d in days)
            SizedBox(
              width: width,
              child: _cell(theme, d, _kind(d), labels),
            ),
        ],
      );
    });
  }

  Widget _cell(ThemeData theme, DateTime d, _DayKind kind, bool labels) {
    final scheme = theme.colorScheme;
    final small = theme.textTheme.labelSmall?.copyWith(letterSpacing: 0);
    return Column(
      children: [
        if (labels)
          Text(weekdayShort[d.weekday - 1],
              maxLines: 1,
              style: small?.copyWith(color: scheme.onSurfaceVariant)),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 1),
          padding: const EdgeInsets.symmetric(vertical: 4),
          constraints: const BoxConstraints(minHeight: 16),
          alignment: labels ? Alignment.center : null,
          decoration: kind.decoration(scheme),
          child: labels
              ? Text('${d.day}',
                  maxLines: 1,
                  style: small?.copyWith(color: kind.textColor(scheme)))
              : null,
        ),
      ],
    );
  }
}
