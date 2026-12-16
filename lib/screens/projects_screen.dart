import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';

/// Projekte anlegen, umbenennen, sortieren und löschen (Einstellungen →
/// Projekte). Das Standardprojekt steht oben; es lässt sich nur umbenennen.
class ProjectsScreen extends StatelessWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final data = state.data;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Projekte')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, null),
        icon: const Icon(Icons.add),
        label: const Text('Projekt'),
      ),
      // Projekte per Griff (Maus und Touch) umsortieren; die Reihenfolge
      // gilt überall, wo Projekte aufgelistet werden.
      body: ReorderableListView.builder(
        padding: const EdgeInsets.only(bottom: 88),
        buildDefaultDragHandles: false,
        header: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.folder_special_outlined,
                  color: theme.colorScheme.primary),
              title: Text(data.projectName(null)),
              subtitle: const Text(
                  'Standardprojekt – für Arbeitszeiten ohne gewähltes Projekt'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _renameDefault(context),
            ),
            const Divider(height: 1),
            if (data.projects.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Noch keine weiteren Projekte.',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
          ],
        ),
        itemCount: data.projects.length,
        onReorderItem: state.moveProject,
        itemBuilder: (context, i) {
          final p = data.projects[i];
          return ListTile(
            key: ValueKey(p.id),
            leading: data.projects.length < 2
                ? const Icon(Icons.folder_outlined)
                : ReorderableDragStartListener(
                    index: i,
                    child: const MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: Tooltip(
                        message: 'Ziehen zum Sortieren',
                        child: Icon(Icons.drag_indicator),
                      ),
                    ),
                  ),
            title: Text(p.name),
            trailing: IconButton(
              tooltip: 'Löschen',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(context, p),
            ),
            onTap: () => _edit(context, p),
          );
        },
      ),
    );
  }

  Future<void> _renameDefault(BuildContext context) {
    final state = context.read<AppState>();
    return _askName(
      context,
      title: 'Standardprojekt umbenennen',
      initial: state.data.projectName(null),
      save: state.renameDefaultProject,
    );
  }

  /// [project] umbenennen bzw. – ohne – ein neues anlegen.
  Future<void> _edit(BuildContext context, Project? project) {
    final state = context.read<AppState>();
    // Einmal vergeben: Ein zweiter Klick legt kein zweites Projekt an.
    final id = project?.id ?? newId();
    return _askName(
      context,
      title: project == null ? 'Neues Projekt' : 'Projekt umbenennen',
      initial: project?.name ?? '',
      save: (name) => state.upsertProject(Project(id: id, name: name)),
    );
  }

  Future<void> _delete(BuildContext context, Project project) async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final fallback = state.data.projectName(null);
    final booked = state.data.bookedOnProjects(only: project.id);
    var writeNotes = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: Text('„${project.name}“ löschen?'),
          // Auf breiten Fenstern nicht über die ganze Breite.
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(booked == 0
                  ? 'Auf dieses Projekt ist keine Arbeitszeit gebucht.'
                  : '${booked == 1 ? 'Eine Arbeitszeit ist' : '$booked Arbeitszeiten sind'} '
                      'auf dieses Projekt gebucht. Sie bleiben erhalten und '
                      'zählen danach zum Standardprojekt „$fallback“.'),
              if (booked > 0)
                CheckboxListTile(
                  contentPadding: const EdgeInsets.only(top: 8),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Projektnamen in die Notiz schreiben'),
                  subtitle: Text('„Projekt: ${project.name}“ bei '
                      '${booked == 1 ? 'dieser Arbeitszeit' : 'jeder dieser Arbeitszeiten'}'),
                  value: writeNotes,
                  onChanged: (v) => setState(() => writeNotes = v ?? false),
                ),
            ],
          ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Abbrechen')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Löschen')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final skipped =
        await state.deleteProject(project.id, writeNotes: writeNotes);
    showSkippedProjectNotes(messenger, skipped);
  }
}

/// Weist darauf hin, dass der Projektname bei [skipped] Arbeitszeiten nicht
/// in die Notiz passte (siehe [AppData.writeProjectNotes]).
void showSkippedProjectNotes(ScaffoldMessengerState messenger, int skipped) {
  if (skipped == 0) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(
          '${skipped == 1 ? 'Bei einer Arbeitszeit' : 'Bei $skipped Arbeitszeiten'} '
          'ist die Notiz schon zu lang – dort steht der Projektname nicht.'),
      duration: const Duration(seconds: 10),
    ));
}

/// Fragt einen Projektnamen ab. [save] speichert ihn und gibt eine
/// Fehlermeldung zurück, falls er nicht passt – dann bleibt der Dialog offen.
Future<void> _askName(
  BuildContext context, {
  required String title,
  required String initial,
  required Future<String?> Function(String name) save,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _NameDialog(title: title, initial: initial, save: save),
    );

class _NameDialog extends StatefulWidget {
  const _NameDialog(
      {required this.title, required this.initial, required this.save});

  final String title;
  final String initial;
  final Future<String?> Function(String name) save;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final name = _controller.text.trim();
    if (name == widget.initial && name.isNotEmpty) {
      Navigator.pop(context);
      return;
    }
    setState(() => _saving = true);
    final error = await widget.save(name);
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: maxProjectNameLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: 'Name', errorText: _error),
          // Statt onSubmitted: Das Feld behält so den Fokus, falls der Name
          // nicht passt und korrigiert werden muss.
          onEditingComplete: _submit,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Abbrechen')),
          FilledButton(
              onPressed: _saving ? null : _submit,
              child: const Text('Speichern')),
        ],
      );
}
