import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../format.dart';
import '../../models.dart';
import '../projects_screen.dart';

/// Speichert eine Einstellung. Gilt eine Änderung am Stundenkonto erst ab
/// heute (siehe [AppState.updateSettings]), lässt sie sich per Snackbar auch
/// rückwirkend anwenden.
Future<void> changeSettings(
    BuildContext context, void Function(Settings s) change) async {
  final state = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  if (!await state.updateSettings(change)) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: const Text(
          'Gilt ab heute – das Stundenkonto bis gestern bleibt unverändert.'),
      duration: const Duration(seconds: 10),
      action: SnackBarAction(
        label: 'Rückwirkend',
        onPressed: state.applySettingsRetroactively,
      ),
    ));
}

/// Schaltet das Buchen auf Projekte aus. Sind Arbeitszeiten auf Projekte
/// gebucht, wird vorher gefragt, ob der Projektname in ihre Notiz
/// geschrieben werden soll – ausgeschaltet zeigt ihn sonst nichts mehr an.
Future<void> disableProjects(BuildContext context) async {
  final state = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  final booked = state.data.bookedOnProjects();
  var writeNotes = false;
  if (booked > 0) {
    final answer = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Projekte in die Notizen schreiben?'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            '${booked == 1 ? 'Eine Arbeitszeit ist' : '$booked Arbeitszeiten sind'} '
            'auf Projekte gebucht. Ohne Projekte wird das nicht mehr '
            'angezeigt – auf Wunsch schreibt AnTaTime den Projektnamen '
            '(„Projekt: Name“) in die Notiz der jeweiligen Arbeitszeit.\n\n'
            'Die Buchungen bleiben in jedem Fall gespeichert und sind wieder '
            'da, sobald Projekte erneut eingeschaltet werden.'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Abbrechen')),
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Nein')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('In Notizen schreiben')),
        ],
      ),
    );
    if (answer == null) return;
    writeNotes = answer;
  }
  showSkippedProjectNotes(
      messenger, await state.disableProjectBooking(writeNotes: writeNotes));
}

/// Gerüst einer Unterseite der Einstellungen: Titel, optional ein
/// einleitender Hinweis ([intro], z. B. „Gilt nur auf diesem Gerät“) und am
/// Ende Erläuterungen ([footer]), die nicht in jede Zeile gehören.
///
/// Auf breiten Bildschirmen steht die Seite rechts neben der Übersicht
/// (siehe [SettingsScreen]); ohne Seite zum Zurückgehen hat sie dann auch
/// keinen Zurück-Pfeil.
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    required this.children,
    this.intro,
    this.footer = const [],
  });

  final String title;
  final String? intro;
  final List<Widget> children;
  final List<String> footer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (intro != null) SettingsIntro(intro!),
          ...children,
          for (final f in footer) SettingsHint(f),
        ],
      ),
    );
  }
}

/// Hinweis oben auf einer Unterseite, z. B. ob die Einstellungen
/// synchronisiert werden.
class SettingsIntro extends StatelessWidget {
  const SettingsIntro(this.text, {super.key, this.icon = Icons.info_outline});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: theme.textTheme.bodySmall?.copyWith(color: color)),
          ),
        ],
      ),
    );
  }
}

/// Erläuterung unter den Einstellungen einer Seite.
class SettingsHint extends StatelessWidget {
  const SettingsHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Text(text, style: Theme.of(context).textTheme.bodySmall),
      );
}

/// Zwischenüberschrift innerhalb einer Seite.
class SettingsSection extends StatelessWidget {
  const SettingsSection(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
        child: Text(title,
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}

/// Uhrzeit wählen (Minuten nach Mitternacht).
Future<int?> pickTime(BuildContext context, int initial, String help) async {
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
    helpText: help,
  );
  return t == null ? null : t.hour * 60 + t.minute;
}

/// Ein Feld in [showSettingsForm].
sealed class FormItem {
  const FormItem(this.label);
  final String label;
}

/// Uhrzeit (Minuten nach Mitternacht); Ergebnis `int`.
class TimeItem extends FormItem {
  const TimeItem(super.label, this.minutes);
  final int minutes;
}

/// Zahl als Text; [parse] liefert den Wert oder `null` (dann [error]).
class NumberItem extends FormItem {
  const NumberItem(
    super.label, {
    required this.initial,
    required this.parse,
    required this.error,
    this.hint,
    this.prefix,
    this.suffix,
    this.decimal = false,
    this.signed = false,
  });

  final String initial;
  final Object? Function(String text) parse;
  final String error;
  final String? hint;
  final String? prefix;
  final String? suffix;
  final bool decimal;

  /// Negative Werte möglich: Die Tastatur bekommt ein Minus (iOS).
  final bool signed;
}

/// Faktor (z. B. „1,5“) als [NumberItem].
NumberItem factorItem(double initial, {String label = 'Faktor'}) => NumberItem(
      label,
      initial: formatFactor(initial),
      parse: parseFactor,
      error: 'Zahl zwischen 0 und 10, z. B. 1,5',
      hint: 'z. B. 1,5',
      prefix: '× ',
      decimal: true,
    );

/// Minuten (1 bis 480) als [NumberItem].
NumberItem minutesItem(String label, int initial) => NumberItem(
      label,
      initial: '$initial',
      parse: (t) => switch (int.tryParse(t.trim())) {
        final v? when v >= 1 && v <= 8 * 60 => v,
        _ => null,
      },
      error: 'Ganze Minuten zwischen 1 und 480',
      hint: 'z. B. 30',
      suffix: 'min',
    );

/// Mehrere zusammengehörige Werte in einem Dialog, z. B. Uhrzeit und Faktor
/// des Abendzuschlags. Liefert die Werte in der Reihenfolge von [items]
/// (Uhrzeiten als `int`, Zahlen wie von [NumberItem.parse]) oder `null`.
///
/// [check] prüft die Werte zusammen und liefert ggf. eine Fehlermeldung.
Future<List<Object>?> showSettingsForm(
  BuildContext context, {
  required String title,
  String? text,
  required List<FormItem> items,
  String? Function(List<Object?> values)? check,
}) =>
    showDialog<List<Object>>(
      context: context,
      builder: (_) =>
          _SettingsForm(title: title, text: text, items: items, check: check),
    );

class _SettingsForm extends StatefulWidget {
  const _SettingsForm(
      {required this.title, this.text, required this.items, this.check});

  final String title;
  final String? text;
  final List<FormItem> items;
  final String? Function(List<Object?> values)? check;

  @override
  State<_SettingsForm> createState() => _SettingsFormState();
}

class _SettingsFormState extends State<_SettingsForm> {
  late final List<int?> _times = [
    for (final i in widget.items) i is TimeItem ? i.minutes : null,
  ];
  late final List<TextEditingController?> _controllers = [
    for (final i in widget.items)
      i is NumberItem ? TextEditingController(text: i.initial) : null,
  ];
  late final List<String?> _errors = List.filled(widget.items.length, null);

  @override
  void dispose() {
    for (final c in _controllers) {
      c?.dispose();
    }
    super.dispose();
  }

  List<Object?> get _values => [
        for (var i = 0; i < widget.items.length; i++)
          switch (widget.items[i]) {
            TimeItem() => _times[i],
            NumberItem(:final parse) => parse(_controllers[i]!.text),
          },
      ];

  void _submit() {
    final values = _values;
    var ok = true;
    setState(() {
      for (var i = 0; i < widget.items.length; i++) {
        final item = widget.items[i];
        _errors[i] = item is NumberItem && values[i] == null ? item.error : null;
        if (_errors[i] != null) ok = false;
      }
    });
    if (!ok || widget.check?.call(values) != null) return;
    Navigator.pop(context, values.cast<Object>());
  }

  @override
  Widget build(BuildContext context) {
    final problem = widget.check?.call(_values);
    var focused = false;
    return AlertDialog(
      title: Text(widget.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.text != null) ...[
              Text(widget.text!),
              const SizedBox(height: 8),
            ],
            for (var i = 0; i < widget.items.length; i++)
              switch (widget.items[i]) {
                TimeItem(:final label) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(label),
                    trailing: OutlinedButton(
                      onPressed: () async {
                        final m = await pickTime(context, _times[i]!, label);
                        if (m != null) setState(() => _times[i] = m);
                      },
                      child: Text('${formatMinutesOfDay(_times[i]!)} Uhr'),
                    ),
                  ),
                final NumberItem n => TextField(
                    controller: _controllers[i],
                    // Nur das erste Textfeld bekommt den Fokus.
                    autofocus: !focused && (focused = true),
                    keyboardType: TextInputType.numberWithOptions(
                        signed: n.signed, decimal: n.decimal),
                    decoration: InputDecoration(
                      labelText: n.label,
                      hintText: n.hint,
                      prefixText: n.prefix,
                      suffixText: n.suffix,
                      errorText: _errors[i],
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _submit(),
                  ),
              },
            if (problem != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(problem,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen')),
        FilledButton(
            onPressed: problem == null ? _submit : null,
            child: const Text('OK')),
      ],
    );
  }
}

/// Fragt einen Faktor ab (siehe [factorItem]).
Future<double?> askFactor(BuildContext context, double initial,
    {String? text}) async {
  final r = await showSettingsForm(context,
      title: 'Faktor', text: text, items: [factorItem(initial)]);
  return r?.first as double?;
}

/// Fragt eine Länge in Minuten ab.
Future<int?> askMinutes(BuildContext context, int initial,
    {String title = 'Länge der Pause'}) async {
  final r = await showSettingsForm(context,
      title: title, items: [minutesItem('Minuten', initial)]);
  return r?.first as int?;
}

/// Fragt einen Stundenwert ab (Format „8“, „7:30“, „7,5“). Ergebnis in Minuten.
Future<int?> askHours(
  BuildContext context, {
  required String title,
  required String hint,
  required String initial,
  bool allowNegative = false,
}) async {
  final r = await showSettingsForm(context, title: title, items: [
    NumberItem(
      'Stunden',
      initial: initial,
      parse: (t) => switch (parseHoursToMinutes(t)) {
        final v? when allowNegative || v >= 0 => v,
        _ => null,
      },
      error: 'Ungültiger Wert',
      hint: hint,
      suffix: 'h',
      decimal: true,
      signed: allowNegative,
    ),
  ]);
  return r?.first as int?;
}

/// Fragt einen Zeitraum (Von/Bis, Minuten nach Mitternacht) ab.
Future<(int, int)?> pickPeriod(
  BuildContext context,
  int from,
  int until, {
  required String title,
  required String hint,
}) async {
  final r = await showSettingsForm(
    context,
    title: title,
    text: hint,
    items: [TimeItem('Von', from), TimeItem('Bis', until)],
    check: periodCheck(0, 1),
  );
  return r == null ? null : (r[0] as int, r[1] as int);
}

/// Prüft in [showSettingsForm], dass „Bis“ (Feld [until]) nicht vor „Von“
/// (Feld [from]) liegt.
String? Function(List<Object?>) periodCheck(int from, int until) =>
    (v) => (v[from] as int) <= (v[until] as int)
        ? null
        : '„Bis“ darf nicht vor „Von“ liegen';

/// Ergebnis der Bundesland-Auswahl (`state == null` = keine Feiertage).
class FederalStateChoice {
  const FederalStateChoice(this.state);
  final FederalState? state;
}

Future<FederalStateChoice?> pickFederalState(
    BuildContext context, FederalState? current,
    {String title = 'Bundesland', String none = 'Keins (keine Feiertage)'}) {
  return showDialog<FederalStateChoice>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text(title),
      children: [
        RadioGroup<FederalState?>(
          groupValue: current,
          onChanged: (v) => Navigator.pop(c, FederalStateChoice(v)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RadioListTile<FederalState?>(
                value: null,
                title: Text(none),
              ),
              for (final fs in FederalState.values)
                RadioListTile<FederalState?>(
                  value: fs,
                  title: Text(fs.label),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
