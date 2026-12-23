import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../absence_calendar.dart';
import '../app_state.dart';
import '../models.dart';
import '../presence.dart';
import 'value_tile.dart';

/// Einstellungen → Automatik → „Abwesenheiten im Kalender“: eigener Kalender
/// auf dem Gerät, den z. B. Google Kalender mit anzeigt (nur Android).
class AbsenceCalendarTile extends StatelessWidget {
  const AbsenceCalendarTile({super.key});

  static Future<void> _edit(BuildContext context) async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final first = state.absenceCalendar == null;
    final config = await showDialog<AbsenceCalendarConfig>(
      context: context,
      builder: (_) => AbsenceCalendarDialog(
          initial: state.absenceCalendar ?? AbsenceCalendarConfig()),
    );
    if (config == null) return;
    if (!await AbsenceCalendarService.instance.requestPermission()) {
      messenger.showSnackBar(SnackBar(
        content: const Text('Der Zugriff auf den Kalender fehlt'),
        action: SnackBarAction(
            label: 'Einstellungen',
            onPressed: PresenceService.instance.openAppSettings),
      ));
      return;
    }
    final error = await state.setAbsenceCalendar(config);
    if (error != null) {
      messenger.showSnackBar(SnackBar(content: Text(error)));
    } else if (first) {
      messenger.showSnackBar(const SnackBar(
        duration: Duration(seconds: 12),
        content: Text('Kalender „Abwesenheiten“ angelegt. Fehlt er in Google '
            'Kalender: dort unter Einstellungen → Konten verwalten '
            '„AnTaTime“ einschalten'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final config = state.absenceCalendar;
    return SettingSwitchTile(
      secondary: const Icon(Icons.edit_calendar_outlined),
      title: const Text('Abwesenheiten im Kalender'),
      subtitle: Text(config == null
          ? 'Eigener Kalender, z. B. für Google Kalender'
          : state.absenceCalendarError ??
              [
                for (final t in AbsenceType.selectable)
                  if (config.types.contains(t)) t.label,
              ].join(', ')),
      value: config != null,
      onTap: () => _edit(context),
      onChanged: (v) => v ? _edit(context) : state.setAbsenceCalendar(null),
    );
  }
}

/// Auswahl, was im Kalender steht.
class AbsenceCalendarDialog extends StatefulWidget {
  const AbsenceCalendarDialog({super.key, required this.initial});

  final AbsenceCalendarConfig initial;

  @override
  State<AbsenceCalendarDialog> createState() => _AbsenceCalendarDialogState();
}

class _AbsenceCalendarDialogState extends State<AbsenceCalendarDialog> {
  late final _types = {...widget.initial.types};
  late bool _notes = widget.initial.notes;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Im Kalender anzeigen'),
        scrollable: true,
        contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final t in AbsenceType.selectable)
              CheckboxListTile(
                title: Text(t.label),
                controlAffinity: ListTileControlAffinity.leading,
                value: _types.contains(t),
                onChanged: (v) =>
                    setState(() => v! ? _types.add(t) : _types.remove(t)),
              ),
            const Divider(),
            SwitchListTile(
              title: const Text('Notizen mitnehmen'),
              value: _notes,
              onChanged: (v) => setState(() => _notes = v),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Abbrechen')),
          FilledButton(
            onPressed: _types.isEmpty
                ? null
                : () => Navigator.pop(context,
                    AbsenceCalendarConfig(types: _types, notes: _notes)),
            child: const Text('OK'),
          ),
        ],
      );
}
