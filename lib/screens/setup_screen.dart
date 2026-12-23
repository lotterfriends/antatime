import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../click_cursor.dart';
import '../format.dart';
import '../models.dart';
import '../widgets/value_tile.dart';
import 'settings/settings_common.dart';
import 'settings/settings_pages.dart';

/// Ersteinrichtung beim allerersten Start und nach dem Zurücksetzen der App
/// (siehe [AppState.setupPending]): Arbeitszeit, Bundesland und Stundenkonto in drei kurzen Schritten – oder
/// gleich die Verbindung zu einem anderen Gerät. Alles lässt sich später in
/// den Einstellungen ändern.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  /// Zeigt die Einrichtung, falls sie noch aussteht.
  static Future<void> showIfPending(BuildContext context) async {
    if (!context.read<AppState>().setupPending) return;
    await Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true, builder: (_) => const SetupScreen()));
  }

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late final AppState _state = context.read<AppState>();
  late final Settings _draft =
      Settings.fromJson(_state.data.settings.toJson());
  final _pages = PageController();
  int _step = 0;
  bool _saving = false;

  /// Schulferien des gewählten Bundeslands im Kalender anzeigen.
  bool _schoolHolidays = false;

  static const _steps = 4;

  @override
  void dispose() {
    _pages.dispose();
    // Auch zurück oder geschlossen: nicht noch einmal fragen.
    _state.finishSetup();
    super.dispose();
  }

  void _go(int step) {
    setState(() => _step = step);
    _pages.animateToPage(step,
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    final d = _draft;
    try {
      final later = await _state.updateSettings((x) {
        x.startDate = d.startDate;
        x.startBalanceMinutes = d.startBalanceMinutes;
        x.federalState = d.federalState;
        x.schoolHolidayState = _schoolHolidays ? d.federalState : null;
      });
      // Bei einem Erfassungsbeginn in der Vergangenheit gilt das Bundesland
      // sonst erst ab heute.
      if (later) await _state.applySettingsRetroactively();
      await _state.saveWorkTimeModel(null, d.workTimeValues());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (mounted) Navigator.pop(context);
  }

  void _syncInstead() {
    Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const SyncSettingsPage()));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        // Schließen über „Überspringen“.
        automaticallyImplyLeading: false,
        title: const Text('AnTaTime einrichten'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Überspringen'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            LinearProgressIndicator(value: (_step + 1) / _steps),
            Expanded(
              child: PageView(
                controller: _pages,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _welcome(theme),
                  _workTime(theme),
                  _holidays(theme),
                  _balance(theme),
                ],
              ),
            ),
            if (_step > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  children: [
                    TextButton(
                        onPressed: () => _go(_step - 1),
                        child: const Text('Zurück')),
                    const Spacer(),
                    FilledButton(
                      onPressed: _saving
                          ? null
                          : _step == _steps - 1
                              ? _finish
                              : _draft.workdays.isEmpty && _step == 1
                                  ? null
                                  : () => _go(_step + 1),
                      child: Text(_step == _steps - 1 ? 'Fertig' : 'Weiter'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _page(ThemeData theme, String title, String text, List<Widget> body) =>
      ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(title, style: theme.textTheme.headlineSmall),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(text, style: theme.textTheme.bodyMedium),
          ),
          ...body,
        ],
      );

  Widget _welcome(ThemeData theme) => _page(
        theme,
        'Willkommen bei AnTaTime',
        'Drei kurze Fragen zu Arbeitszeit, Feiertagen und Stundenkonto – '
            'alles lässt sich später in den Einstellungen ändern.',
        [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: FilledButton.icon(
              icon: const Icon(Icons.arrow_forward),
              label: const Text('Einrichten'),
              onPressed: () => _go(1),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.sync),
              label: const Text('Mit einem anderen Gerät verbinden'),
              onPressed: _syncInstead,
            ),
          ),
          const SettingsHint('Läuft AnTaTime schon auf einem anderen Gerät? '
              'Dann kommen Arbeitszeiten und Einstellungen von dort.'),
        ],
      );

  Widget _workTime(ThemeData theme) {
    final d = _draft;
    return _page(
      theme,
      'Wie viel arbeitest du?',
      'Daraus ergibt sich das Soll je Arbeitstag. Arbeit an freien Tagen '
          'zählt als Überstunden.',
      [
        ValueTile(
          leading: const Icon(Icons.date_range),
          title: const Text('Wochenstunden'),
          subtitle: Text(d.workdays.isEmpty
              ? 'Mindestens einen Arbeitstag wählen'
              : '${formatDuration(Duration(minutes: d.dailyTargetMinutes))} h '
                  'pro Arbeitstag'),
          trailing: Text('${formatHoursNumber(d.weeklyHours)} h',
              style: theme.textTheme.titleMedium),
          onTap: () async {
            final v = await askHours(context,
                title: 'Wochenstunden',
                hint: 'z. B. 40 oder 38:30',
                initial: formatHoursNumber(d.weeklyHours));
            if (v == null || !mounted) return;
            setState(() {
              d.weeklyHours = v / 60;
              if (d.workdays.isNotEmpty) {
                d.dailyHours = d.weeklyHours / d.workdays.length;
              }
            });
          },
        ),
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
                  selected: d.workdays.contains(wd),
                  onSelected: (sel) => setState(() {
                    sel ? d.workdays.add(wd) : d.workdays.remove(wd);
                    // Die Wochenstunden bleiben, das Soll je Tag passt sich an.
                    if (d.workdays.isNotEmpty) {
                      d.dailyHours = d.weeklyHours / d.workdays.length;
                    }
                  }),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _holidays(ThemeData theme) {
    final d = _draft;
    return _page(
      theme,
      'Wo arbeitest du?',
      'Gesetzliche Feiertage des Bundeslands zählen automatisch wie ein '
          'gearbeiteter Tag.',
      [
        ValueTile(
          leading: const Icon(Icons.celebration_outlined),
          title: const Text('Bundesland'),
          trailing: Text(d.federalState?.label ?? 'Keins',
              style: theme.textTheme.titleMedium),
          onTap: () async {
            final v = await pickFederalState(context, d.federalState);
            if (v != null) setState(() => d.federalState = v.state);
          },
        ),
        if (d.federalState != null)
          SettingSwitchTile(
            secondary: const Icon(Icons.school_outlined),
            title: const Text('Schulferien anzeigen'),
            subtitle: const Text('Im Kalender, ohne Wirkung aufs Konto'),
            value: _schoolHolidays,
            onChanged: (v) => setState(() => _schoolHolidays = v),
          ),
      ],
    );
  }

  Widget _balance(ThemeData theme) {
    final d = _draft;
    return _page(
      theme,
      'Ab wann zählt das Stundenkonto?',
      'Hast du schon Überstunden (oder Minusstunden), trag sie als Startwert '
          'ein.',
      [
        ValueTile(
          leading: const Icon(Icons.flag_outlined),
          title: const Text('Erfassungsbeginn'),
          trailing: Text(formatDateShort(d.startDate),
              style: theme.textTheme.titleMedium),
          onTap: () async {
            final v = await showDatePicker(
              context: context,
              initialDate: d.startDate,
              firstDate: DateTime(2000),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (v != null) setState(() => d.startDate = dayOf(v));
          },
        ),
        ValueTile(
          leading: const Icon(Icons.account_balance_wallet_outlined),
          title: const Text('Startwert'),
          subtitle: const Text('Übertrag beim Erfassungsbeginn'),
          trailing: Text(
              '${formatSigned(Duration(minutes: d.startBalanceMinutes))} h',
              style: theme.textTheme.titleMedium),
          onTap: () async {
            final v = await askHours(
              context,
              title: 'Startwert Stundenkonto',
              hint: 'z. B. 12:30 oder -4',
              initial: formatSigned(Duration(minutes: d.startBalanceMinutes))
                  .replaceAll('−', '-'),
              allowNegative: true,
            );
            if (v != null) setState(() => d.startBalanceMinutes = v);
          },
        ),
      ],
    );
  }
}
