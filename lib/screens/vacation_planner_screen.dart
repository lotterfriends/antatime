import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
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

String _range(DateTime from, DateTime to) => from == to
    ? formatDate(from)
    : '${formatDate(from)} – ${formatDate(to)}';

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
              child: Text(
                '${_vacationDays(plan.used)} ergeben ${plan.freeDays} freie '
                'Tage'
                '${plan.unused > 0 ? ' · ${_days(plan.unused, 'Tag bleibt', 'Tage bleiben')} zur freien Verfügung' : ''}',
                style: theme.textTheme.titleSmall,
              ),
            ),
            for (final s in plan.suggestions)
              _Tile(
                // Verlängerungen eingerückt unter ihrem Urlaub.
                indent: s.extension,
                leading: Icon(s.extension
                    ? Icons.add
                    : Icons.beach_access_outlined),
                title: Text(s.extension
                    ? 'Verlängern auf ${_range(s.from, s.to)}'
                    : _range(s.from, s.to)),
                subtitle: Text(
                  '${s.extension ? '+ ' : ''}'
                  '${_vacationDays(s.vacationDays)} (${_taken(s)}) → '
                  '${s.freeDays} Tage frei'
                  '${s.reasons.isEmpty ? '' : '\n${s.reasons.join(' · ')}'}',
                ),
                trailing: s.extension
                    ? OutlinedButton(
                        onPressed: () => _enter(state, s),
                        child: const Text('Eintragen'),
                      )
                    : FilledButton.tonal(
                        onPressed: () => _enter(state, s),
                        child: const Text('Eintragen'),
                      ),
              ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(
              'Vorgeschlagen werden Urlaubstage, die an Feiertagen'
              '${hasClosures ? ' oder in Ferien und Schließzeiten' : ''} '
              'möglichst viele freie Tage am Stück ergeben – das Lohnendste '
              'zuerst, Verlängerungen einzeln darunter. Schon eingetragene '
              'Abwesenheiten bleiben unberührt.',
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
    this.indent = false,
  });

  final Widget leading;
  final Widget title;
  final Widget subtitle;
  final Widget trailing;

  /// Eingerückt (Verlängerung unter ihrem Urlaub).
  final bool indent;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth /
                  MediaQuery.textScalerOf(context).scale(1) <
              480;
          return ListTile(
            contentPadding: indent
                ? const EdgeInsetsDirectional.only(start: 40, end: 24)
                : null,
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
