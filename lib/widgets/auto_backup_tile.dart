import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../backup/auto_backup.dart';
import '../format.dart';
import '../models.dart';
import '../repository.dart';
import 'value_tile.dart';

/// Einstellungen → Daten & Sicherung → „Automatische Sicherungen“: zeigt,
/// wann zuletzt gesichert wurde, und öffnet die Liste zum Wiederherstellen.
/// Im Browser gibt es keine (siehe platform_backup_store_web.dart).
class AutoBackupTile extends StatefulWidget {
  const AutoBackupTile({super.key});

  @override
  State<AutoBackupTile> createState() => _AutoBackupTileState();
}

class _AutoBackupTileState extends State<AutoBackupTile> {
  List<BackupEntry>? _entries;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    List<BackupEntry> entries;
    try {
      entries = await context.read<AppState>().backups?.list() ?? [];
    } catch (e) {
      debugPrint('Sicherungen lesen: $e');
      entries = [];
    }
    if (mounted) setState(() => _entries = entries);
  }

  Future<void> _open() async {
    // Seit dem Öffnen der Seite kann eine dazugekommen sein.
    await _load();
    if (!mounted) return;
    final entry = await showModalBottomSheet<BackupEntry>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _BackupSheet(
          entries: _entries ?? const [],
          cloud: context.read<AppState>().cloudBackup),
    );
    if (entry == null || !mounted) return;
    await _use(context, entry);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (context.read<AppState>().backups == null) {
      return const SizedBox.shrink();
    }
    final entries = _entries;
    return ValueTile(
      leading: const Icon(Icons.history),
      title: const Text('Automatische Sicherungen'),
      subtitle: Text(entries == null || entries.isEmpty
          ? 'Jede Woche auf diesem Gerät – noch keine vorhanden'
          : 'Jede Woche auf diesem Gerät – '
              'zuletzt am ${formatDateShort(entries.first.at)}'),
      onTap: _open,
    );
  }
}

class _BackupSheet extends StatelessWidget {
  const _BackupSheet({required this.entries, required this.cloud});

  final List<BackupEntry> entries;

  /// Kommen sie mit der Gerätesicherung ins Google-Konto?
  final bool cloud;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                  'Die App hebt die letzten ${AutoBackup.keepWeekly} '
                  'Sicherungen auf. ${cloud ? 'Sie liegen auf diesem Gerät und '
                      'kommen mit der Gerätesicherung in dein Google-Konto.' : 'Sie liegen nur auf diesem Gerät: Gegen dessen Verlust '
                      'hilft eine exportierte Datei.'}'),
            ),
            if (entries.isEmpty)
              const ListTile(title: Text('Noch keine Sicherung vorhanden')),
            for (final e in entries)
              ListTile(
                leading: Icon(e.beforeReplace
                    ? Icons.settings_backup_restore
                    : Icons.event_available_outlined),
                title: Text('${formatDate(e.at)}, ${formatTime(e.at)} Uhr'),
                subtitle: Text(e.beforeReplace
                    ? 'Vor einem Import oder Wiederherstellen'
                    : 'Wöchentliche Sicherung'),
                onTap: () => Navigator.pop(context, e),
              ),
          ],
        ),
      );
}

enum _Action { addMissing, replace, save }

/// Fragt, was mit der Sicherung [entry] geschehen soll, und führt es aus.
Future<void> _use(BuildContext context, BackupEntry entry) async {
  final state = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  void show(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));

  final String text;
  final AppData backup;
  try {
    text = await state.backups!.read(entry);
    backup = Repository.importJson(text);
  } catch (e) {
    show('Die Sicherung lässt sich nicht lesen.');
    return;
  }
  if (!context.mounted) return;
  // Auf einer eigenen Kopie: Wiederhergestellt wird mit frischen Daten.
  final preview = Repository.importJson(text);
  endRunningSessions(preview, state.data, entry.at);
  final missing = MissingEntries.of(preview, state.data, DateTime.now());
  final sync = state.sync.enabled;
  final date = formatDateShort(entry.at);

  final action = await showDialog<_Action>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text('Sicherung vom $date'),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text('Enthält ${backup.sessions.length} '
              '${backup.sessions.length == 1 ? 'Arbeitszeit' : 'Arbeitszeiten'} und '
              '${backup.absences.length} '
              '${backup.absences.length == 1 ? 'Abwesenheit' : 'Abwesenheiten'}.'
              '${sync ? ' Was du zurückholst, geht auch an deine anderen Geräte.' : ''}'),
        ),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: const Icon(Icons.playlist_add),
          title: const Text('Fehlendes ergänzen'),
          subtitle: Text(missing.isEmpty
              ? 'Aus dieser Sicherung fehlt heute nichts'
              : 'Holt zurück, was heute fehlt: ${missing.describe()}. '
                  'Alles andere bleibt'),
          enabled: !missing.isEmpty,
          onTap: () => Navigator.pop(c, _Action.addMissing),
        ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: const Icon(Icons.restore),
          title: const Text('Alles ersetzen'),
          subtitle: const Text('Setzt alle Daten und Einstellungen auf den '
              'damaligen Stand'),
          onTap: () => Navigator.pop(c, _Action.replace),
        ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: const Icon(Icons.save_alt),
          title: const Text('Als Datei speichern'),
          onTap: () => Navigator.pop(c, _Action.save),
        ),
      ],
    ),
  );
  if (action == null || !context.mounted) return;

  try {
    switch (action) {
      case _Action.addMissing:
        await state.addMissingFromBackup(backup, entry.at);
        show('Ergänzt: ${missing.describe()}');
      case _Action.replace:
        if (!await _confirmReplace(context, date)) return;
        await state.restoreBackup(backup, entry.at);
        show('Stand vom $date wiederhergestellt');
      case _Action.save:
        final uri = await FilePicker.saveFile(
          dialogTitle: 'Sicherung speichern',
          fileName: entry.name,
          bytes: utf8.encode(text),
          mimeType: 'application/json',
        );
        if (uri != null) show('Sicherung gespeichert');
    }
  } catch (e) {
    show('Das hat nicht geklappt: $e');
  }
}

Future<bool> _confirmReplace(BuildContext context, String date) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Alles ersetzen?'),
        content: Text('Was seit dem $date erfasst oder geändert wurde, ist '
            'danach weg. Der heutige Stand wird vorher gesichert und steht '
            'dann ebenfalls in der Liste.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Ersetzen')),
        ],
      ),
    ) ??
    false;
