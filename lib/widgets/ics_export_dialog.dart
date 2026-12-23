import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../ics_export.dart';
import '../models.dart';

/// Fragt, welche Abwesenheiten in die Kalenderdatei sollen, und speichert sie.
Future<void> exportAbsencesAsIcs(BuildContext context) async {
  final state = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  final choice = await showDialog<({List<Absence> absences, bool notes})>(
    context: context,
    builder: (_) => IcsExportDialog(
      absences: [...state.data.absences, ...state.data.closures],
      today: dayOf(state.now),
    ),
  );
  if (choice == null) return;
  try {
    final ics = exportIcs(choice.absences, notes: choice.notes);
    final uri = await FilePicker.saveFile(
      dialogTitle: 'Kalenderdatei speichern',
      fileName: 'antatime-abwesenheiten-${dayKey(DateTime.now())}.ics',
      bytes: Uint8List.fromList(utf8.encode(ics)),
      mimeType: 'text/calendar',
    );
    // Im Web lädt der Browser die Datei herunter; es kommt immer null.
    if (uri == null && !kIsWeb) return;
    messenger.showSnackBar(const SnackBar(
        content: Text(
            'Kalenderdatei ${kIsWeb ? 'heruntergeladen' : 'gespeichert'}')));
  } catch (e) {
    messenger.showSnackBar(
        SnackBar(content: Text('Kalenderdatei fehlgeschlagen: $e')));
  }
}

/// Auswahl für die Kalenderdatei: Arten, Vergangenes und Notizen. Krankheit
/// ist zunächst abgewählt – die Datei landet oft in einem geteilten Kalender.
class IcsExportDialog extends StatefulWidget {
  const IcsExportDialog(
      {super.key, required this.absences, required this.today});

  final List<Absence> absences;
  final DateTime today;

  @override
  State<IcsExportDialog> createState() => _IcsExportDialogState();
}

class _IcsExportDialogState extends State<IcsExportDialog> {
  final _types = {
    AbsenceType.vacation,
    AbsenceType.overtime,
    AbsenceType.other,
  };
  bool _past = false;
  bool _notes = false;

  @override
  Widget build(BuildContext context) {
    final inPeriod = [
      for (final a in widget.absences)
        if (_past || !a.to.isBefore(widget.today)) a,
    ];
    final chosen = [
      for (final a in inPeriod)
        if (_types.contains(a.type)) a,
    ];
    final n = chosen.length;
    return AlertDialog(
      title: const Text('Als Kalenderdatei exportieren'),
      scrollable: true,
      contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final t in AbsenceType.selectable)
            if (widget.absences.any((a) => a.type == t))
              CheckboxListTile(
                title: Text(t.label),
                secondary:
                    Text('${inPeriod.where((a) => a.type == t).length}'),
                controlAffinity: ListTileControlAffinity.leading,
                value: _types.contains(t),
                onChanged: (v) => setState(
                    () => v! ? _types.add(t) : _types.remove(t)),
              ),
          const Divider(),
          SwitchListTile(
            title: const Text('Auch vergangene'),
            value: _past,
            onChanged: (v) => setState(() => _past = v),
          ),
          SwitchListTile(
            title: const Text('Notizen mitnehmen'),
            value: _notes,
            onChanged: (v) => setState(() => _notes = v),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              'Google Kalender importiert die Datei nur am Computer: '
              'Einstellungen → Importieren & Exportieren. Spätere Änderungen '
              'in AnTaTime kommen erst mit einem neuen Export in den Kalender, '
              'Gelöschtes muss dort von Hand entfernt werden.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen')),
        FilledButton(
          onPressed: n == 0
              ? null
              : () =>
                  Navigator.pop(context, (absences: chosen, notes: _notes)),
          child: Text(switch (n) {
            0 => 'Nichts ausgewählt',
            1 => '1 Termin exportieren',
            _ => '$n Termine exportieren',
          }),
        ),
      ],
    );
  }
}
