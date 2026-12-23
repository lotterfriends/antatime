import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../screens/setup_screen.dart';
import 'value_tile.dart';

/// Einstellungen → Daten & Sicherung → „App zurücksetzen“: löscht nach einer
/// Sicherheitsabfrage alle Arbeitszeiten, Abwesenheiten und Einstellungen
/// auf diesem Gerät – bei eingerichtetem Sync auf Wunsch auch die Daten auf
/// dem Server. Danach öffnet sich die Ersteinrichtung. Rot, weil sich das
/// nicht rückgängig machen lässt.
class ResetTile extends StatelessWidget {
  const ResetTile({super.key});

  @override
  Widget build(BuildContext context) {
    final danger = Theme.of(context).colorScheme.error;
    return ValueTile(
      leading: Icon(Icons.delete_forever_outlined, color: danger),
      title: Text('App zurücksetzen', style: TextStyle(color: danger)),
      subtitle: const Text('Löscht alle Arbeitszeiten, Abwesenheiten und '
          'Einstellungen auf diesem Gerät – nicht rückgängig zu machen'),
      onTap: () => _reset(context),
    );
  }

  static Future<void> _reset(BuildContext context) async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final deleteRemote = await showDialog<bool>(
      context: context,
      builder: (c) => _ResetDialog(
        sessions: state.data.sessions.length,
        absences: state.data.absences.length,
        sync: state.sync.enabled,
        backups: state.backups != null,
      ),
    );
    if (deleteRemote == null || !navigator.mounted) return;
    // Sperrt die Bedienung: Auf dem Server zu löschen kann dauern, und ein
    // zweites Zurücksetzen würde die Ersteinrichtung des ersten schließen.
    final progress = DialogRoute<void>(
      context: navigator.context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(child: CircularProgressIndicator()),
      ),
    );
    unawaited(navigator.push(progress));
    final bool ok;
    try {
      ok = await state.resetApp(deleteRemote: deleteRemote);
    } finally {
      if (progress.isActive) navigator.removeRoute(progress);
    }
    messenger.hideCurrentSnackBar();
    // Hat alles geklappt, zeigt das schon die Ersteinrichtung.
    if (!ok || !state.backupsCleared) {
      messenger.showSnackBar(SnackBar(
        content: Text(!ok
            ? 'Keine Verbindung zum Server – nichts gelöscht.'
            : 'AnTaTime wurde zurückgesetzt, aber nicht alle '
                'automatischen Sicherungen ließen sich löschen.'),
      ));
    }
    if (!ok || !navigator.mounted) return;
    // Wie beim allerersten Start – danach nicht zurück auf die Unterseite.
    navigator.popUntil((route) => route.isFirst);
    await SetupScreen.showIfPending(navigator.context);
  }
}

/// Sicherheitsabfrage; liefert, ob auch auf dem Server gelöscht werden soll
/// (`null` = abgebrochen).
class _ResetDialog extends StatefulWidget {
  const _ResetDialog({
    required this.sessions,
    required this.absences,
    required this.sync,
    required this.backups,
  });

  final int sessions;
  final int absences;

  /// Ist die Synchronisation eingerichtet?
  final bool sync;

  /// Gibt es hier automatische Sicherungen?
  final bool backups;

  @override
  State<_ResetDialog> createState() => _ResetDialogState();
}

class _ResetDialogState extends State<_ResetDialog> {
  bool _deleteRemote = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: scheme.error, size: 32),
      title: const Text('App zurücksetzen?'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Auf diesem Gerät werden '
              '${widget.sessions} ${widget.sessions == 1 ? 'Arbeitszeit' : 'Arbeitszeiten'}, '
              '${widget.absences} ${widget.absences == 1 ? 'Abwesenheit' : 'Abwesenheiten'} '
              'und alle Einstellungen unwiderruflich gelöscht'
              '${widget.backups ? ', auch die automatischen Sicherungen' : ''}.'),
          const SizedBox(height: 12),
          const Text('Wer die Daten behalten möchte, legt vorher über '
              '„Exportieren“ eine Sicherung an.'),
          if (widget.sync) ...[
            const SizedBox(height: 12),
            Text(_deleteRemote
                ? 'Die Synchronisation endet auf allen Geräten, und der Code '
                    'ist nicht mehr verwendbar. Was auf den anderen Geräten '
                    'gespeichert ist, bleibt dort erhalten.'
                : 'Die Synchronisation wird auf diesem Gerät beendet. Die '
                    'Daten auf dem Server und auf den anderen Geräten '
                    'bleiben erhalten.'),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Auch die Daten auf dem Server löschen'),
              value: _deleteRemote,
              onChanged: (v) => setState(() => _deleteRemote = v ?? false),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen')),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: scheme.error, foregroundColor: scheme.onError),
          onPressed: () => Navigator.pop(context, _deleteRemote),
          child: const Text('Alles löschen'),
        ),
      ],
    );
  }
}
