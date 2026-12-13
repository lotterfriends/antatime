import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import '../vacation_account.dart';
import '../widgets/value_tile.dart';
import 'vacation_planner_screen.dart';

/// Tage wie „1 Tag“ oder „2,5 Tage“.
String formatVacationDays(double n) =>
    '${formatHoursNumber(n)} ${n == 1 || n == -1 ? 'Tag' : 'Tage'}';

/// Tag ohne Jahr, z. B. „31.03.“.
String _dayMonth(DateTime d) => formatDateShort(d).substring(0, 6);

/// Urlaubskonto je Jahr: Anspruch, Übertrag aus dem Vorjahr (samt Verfall),
/// genommener und geplanter Urlaub und Rest.
class VacationAccountScreen extends StatefulWidget {
  const VacationAccountScreen({super.key, this.year});

  /// Zuerst gezeigtes Jahr; ohne Angabe das laufende.
  final int? year;

  @override
  State<VacationAccountScreen> createState() => _VacationAccountScreenState();
}

class _VacationAccountScreenState extends State<VacationAccountScreen> {
  int? _year;

  /// Zuletzt berechneter Stand samt dem, wovon er abhängt – die Seite baut
  /// sich bei laufender Zeiterfassung jede Sekunde neu auf.
  List<Object?>? _key;
  VacationYear? _account;

  Future<void> _editEntitlement(AppState state, VacationYear a) async {
    final s = state.data.settings;
    final next = (s.vacationEntitlement.keys.where((y) => y > a.year).toList()
          ..sort())
        .firstOrNull;
    final r = await _askDays(
      context,
      title: 'Urlaubsanspruch ${a.year}',
      initial: a.entitlement,
      help: next == null
          ? 'Gilt ab ${a.year} bis auf Weiteres.'
          : 'Gilt von ${a.year} bis ${next - 1}.',
    );
    if (r?.value case final v?) await state.setVacationDays(a.year, v);
  }

  Future<void> _editCarryOver(AppState state, VacationYear a) async {
    final first = a.year == state.data.settings.startDate.year;
    final r = await _askDays(
      context,
      title: 'Übertrag aus ${a.year - 1}',
      initial: a.carryOver,
      allowNegative: true,
      help: first
          ? 'Resturlaub aus dem Jahr vor dem Erfassungsbeginn; negativ, wenn '
              'schon Urlaub aus ${a.year} genommen wurde.'
          : 'Sonst der Rest aus ${a.year - 1}.',
      resetLabel: a.carryOverManual ? (first ? 'Kein Übertrag' : 'Berechnen') : null,
    );
    if (r == null) return;
    await state.setVacationCarryOver(a.year, r.value);
  }

  Future<void> _editExpiry(AppState state, int year) async {
    final current = state.data.settings.vacationExpiryIn(year) ??
        DateTime(year, 3, 31);
    final d = await showDatePicker(
      context: context,
      helpText: 'Übertrag verfällt nach',
      initialDate: current,
      firstDate: DateTime(year),
      lastDate: DateTime(year, 12, 31),
    );
    if (d == null) return;
    String two(int n) => n.toString().padLeft(2, '0');
    await state.setVacationExpiry('${two(d.month)}-${two(d.day)}');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final today = dayOf(state.now);
    final firstYear = state.data.settings.startDate.year;
    final lastYear = today.year + 2;
    final year =
        (_year ?? widget.year ?? today.year).clamp(firstYear, lastYear);
    final key = [
      state.data,
      state.data.absences.length,
      _settingsKey(state.data.settings),
      today,
      year,
    ];
    final old = _key;
    if (old == null ||
        !identical(old[0], key[0]) ||
        !listEquals(old.sublist(1), key.sublist(1))) {
      _key = key;
      _account = vacationAccount(state.calc, year, today);
    }
    final a = _account!;
    final s = state.data.settings;
    final expiry = a.expiry;
    final restColor =
        a.rest < 0 ? theme.colorScheme.error : theme.colorScheme.primary;
    TextStyle? value([Color? color]) =>
        theme.textTheme.titleMedium?.copyWith(color: color);

    return Scaffold(
      appBar: AppBar(title: const Text('Urlaubskonto')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  tooltip: 'Voriges Jahr',
                  onPressed: year > firstYear
                      ? () => setState(() => _year = year - 1)
                      : null,
                ),
                SizedBox(
                  width: 96,
                  child: Text('$year',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Nächstes Jahr',
                  onPressed: year < lastYear
                      ? () => setState(() => _year = year + 1)
                      : null,
                ),
              ],
            ),
          ),
          ValueTile(
            leading: const Icon(Icons.beach_access_outlined),
            title: const Text('Anspruch'),
            subtitle: Text(switch (s.vacationEntitlementSince(year)) {
              final since? => 'Seit $since',
              null when s.vacationEntitlement.isEmpty => 'Standard',
              null => 'Seit Erfassungsbeginn',
            }),
            trailing: Text(formatVacationDays(a.entitlement), style: value()),
            onTap: () => _editEntitlement(state, a),
          ),
          ValueTile(
            leading: const Icon(Icons.redo),
            title: Text('Übertrag aus ${year - 1}'),
            subtitle: Text(a.carryOverManual
                ? 'Von Hand festgelegt'
                : year == firstYear
                    ? 'Vor dem Erfassungsbeginn – antippen zum Festlegen'
                    : 'Rest aus ${year - 1}'),
            trailing: Text(formatVacationDays(a.carryOver), style: value()),
            onTap: () => _editCarryOver(state, a),
          ),
          if (a.forfeited > 0 && expiry != null)
            ListTile(
              leading: Icon(Icons.warning_amber_rounded,
                  color: theme.colorScheme.error),
              title: Text(a.expired
                  ? '${formatVacationDays(a.forfeited)} Übertrag verfallen'
                  : '${formatVacationDays(a.forfeited)} Übertrag verfallen '
                      'nach dem ${_dayMonth(expiry)}'),
              subtitle: Text(a.expired
                  ? 'Nicht bis zum ${formatDateShort(expiry)} genommen.'
                  : 'Wenn bis dahin kein weiterer Urlaub eingetragen wird.'),
            ),
          const Divider(),
          // Vergangene Jahre haben nichts Geplantes, künftige nichts
          // Genommenes.
          if (year <= today.year)
            ValueTile(
              leading: const Icon(Icons.event_available_outlined),
              title: const Text('Genommen'),
              subtitle:
                  Text(year < today.year ? 'Im ganzen Jahr' : 'Bis heute'),
              trailing: Text(formatVacationDays(a.taken), style: value()),
            ),
          if (year >= today.year)
            ValueTile(
              leading: const Icon(Icons.event_outlined),
              title: const Text('Geplant'),
              subtitle: Text(
                  year > today.year ? 'Eingetragen' : 'Ab morgen eingetragen'),
              trailing: Text(formatVacationDays(a.planned), style: value()),
            ),
          const Divider(),
          ValueTile(
            leading: Icon(Icons.savings_outlined, color: restColor),
            title: const Text('Rest'),
            subtitle: Text(a.rest < 0
                ? 'Mehr Urlaub eingetragen als vorhanden'
                : 'Noch nicht eingetragen – Übertrag nach ${year + 1}'),
            trailing: Text(formatVacationDays(a.rest),
                style: value(restColor)?.copyWith(fontWeight: FontWeight.bold)),
          ),
          if (year >= today.year && year <= today.year + 1 && a.rest > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.lightbulb_outline),
                  label: const Text('Urlaub vorschlagen'),
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const VacationPlannerScreen())),
                ),
              ),
            ),
          const Divider(),
          SettingSwitchTile(
            secondary: const Icon(Icons.hourglass_bottom),
            title: const Text('Übertrag verfällt'),
            subtitle: Text(expiry != null
                ? 'Resturlaub aus dem Vorjahr ist bis zum '
                    '${_dayMonth(expiry)} zu nehmen'
                : 'Resturlaub bleibt unbegrenzt erhalten'),
            value: expiry != null,
            onChanged: (v) => state.setVacationExpiry(
                v ? Settings.defaultVacationExpiry : ''),
          ),
          if (expiry != null)
            ValueTile(
              leading: const SizedBox(width: 24),
              title: const Text('Verfällt nach dem'),
              trailing: Text(_dayMonth(expiry), style: value()),
              onTap: () => _editExpiry(state, year),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              'Gezählt werden Urlaubstage an Arbeitstagen ohne Feiertage, '
              'halbe Feiertage halb. Urlaub zu Jahresbeginn verbraucht zuerst '
              'den Übertrag. Anspruch, Übertrag und Verfall werden mit den '
              'anderen Geräten synchronisiert.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Vergleichswert der Einstellungen (ändern sich Anspruch oder Verfall,
/// wird neu gerechnet).
String _settingsKey(Settings s) => '${s.vacationEntitlement}|${s.vacationCarryOver}|'
    '${s.vacationExpiry}|${s.startDate}';

/// Fragt eine Anzahl Tage ab (ganze oder halbe). Ergebnis `null` =
/// abgebrochen; `value: null` = [resetLabel] gewählt.
Future<({double? value})?> _askDays(
  BuildContext context, {
  required String title,
  required double initial,
  String? help,
  bool allowNegative = false,
  String? resetLabel,
}) =>
    showDialog<({double? value})>(
      context: context,
      builder: (_) => _DaysDialog(
        title: title,
        initial: initial,
        help: help,
        allowNegative: allowNegative,
        resetLabel: resetLabel,
      ),
    );

class _DaysDialog extends StatefulWidget {
  const _DaysDialog({
    required this.title,
    required this.initial,
    this.help,
    this.allowNegative = false,
    this.resetLabel,
  });

  final String title;
  final double initial;
  final String? help;
  final bool allowNegative;
  final String? resetLabel;

  @override
  State<_DaysDialog> createState() => _DaysDialogState();
}

class _DaysDialogState extends State<_DaysDialog> {
  late final _controller =
      TextEditingController(text: formatHoursNumber(widget.initial));
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final v = double.tryParse(_controller.text.trim().replaceAll(',', '.'));
    if (v == null ||
        !v.isFinite ||
        (v * 2).roundToDouble() != v * 2 ||
        (!widget.allowNegative && v < 0) ||
        v.abs() > 365) {
      setState(() => _error = 'Ganze oder halbe Tage, z. B. 28 oder 2,5');
      return;
    }
    Navigator.pop(context, (value: v));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.numberWithOptions(
                  decimal: true, signed: widget.allowNegative),
              decoration:
                  InputDecoration(suffixText: 'Tage', errorText: _error),
              onSubmitted: (_) => _submit(),
            ),
            if (widget.help case final help?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(help, style: Theme.of(context).textTheme.bodySmall),
              ),
          ],
        ),
        actions: [
          if (widget.resetLabel case final label?)
            TextButton(
                onPressed: () => Navigator.pop(context, (value: null)),
                child: Text(label)),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Abbrechen')),
          FilledButton(onPressed: _submit, child: const Text('OK')),
        ],
      );
}
