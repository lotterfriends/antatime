import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../widgets/project_color.dart';

/// Projekte anlegen, umbenennen, sortieren, archivieren und löschen
/// (Einstellungen → Projekte). Das Standardprojekt steht oben; es lässt sich
/// nur umbenennen. Archivierte Projekte stehen unten in einem eigenen
/// Abschnitt und lassen sich von dort zurückholen.
/// Mit Projektfarben ([Settings.projectColors]) lässt sich beim Anlegen und
/// Bearbeiten auch die Farbe wählen.
class ProjectsScreen extends StatelessWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final data = state.data;
    final theme = Theme.of(context);
    final active = data.activeProjects;
    final archived = data.archivedProjectList;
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
            if (active.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  archived.isEmpty
                      ? 'Noch keine weiteren Projekte.'
                      : 'Keine weiteren aktiven Projekte.',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
          ],
        ),
        // Archivierte: abgeschlossen, stehen nirgends mehr zur Wahl – hier
        // zurückhaltender und ohne Sortieren.
        footer: archived.isEmpty
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Semantics(
                      header: true,
                      child: Text('Archiviert',
                          style: theme.textTheme.titleSmall
                              ?.copyWith(color: theme.colorScheme.primary)),
                    ),
                  ),
                  for (final p in archived)
                    ListTile(
                      leading: const Icon(Icons.inventory_2_outlined),
                      title: ProjectLabel(data: data, id: p.id),
                      textColor: theme.colorScheme.onSurfaceVariant,
                      iconColor: theme.colorScheme.onSurfaceVariant,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Zurückholen',
                            icon: const Icon(Icons.unarchive_outlined),
                            onPressed: () =>
                                state.setProjectArchived(p.id, false),
                          ),
                          IconButton(
                            tooltip: 'Löschen',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _delete(context, p),
                          ),
                        ],
                      ),
                      onTap: () => _edit(context, p),
                    ),
                ],
              ),
        itemCount: active.length,
        onReorderItem: state.moveProject,
        itemBuilder: (context, i) {
          final p = active[i];
          return ListTile(
            key: ValueKey(p.id),
            leading: active.length < 2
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
            title: ProjectLabel(data: data, id: p.id),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Archivieren',
                  icon: const Icon(Icons.archive_outlined),
                  onPressed: () => _archive(context, p),
                ),
                IconButton(
                  tooltip: 'Löschen',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _delete(context, p),
                ),
              ],
            ),
            onTap: () => _edit(context, p),
          );
        },
      ),
    );
  }

  /// Archiviert [project] – ohne Rückfrage, dafür mit „Rückgängig“: Es geht
  /// nichts verloren.
  Future<void> _archive(BuildContext context, Project project) async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    await state.setProjectArchived(project.id, true);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('„${project.name}“ archiviert – steht nicht mehr zur '
            'Wahl, die Arbeitszeiten bleiben'),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: 'Rückgängig',
          onPressed: () => state.setProjectArchived(project.id, false),
        ),
      ));
  }

  Future<void> _renameDefault(BuildContext context) {
    final state = context.read<AppState>();
    return _askName(
      context,
      title: 'Standardprojekt umbenennen',
      initial: state.data.projectName(null),
      save: (name, _) => state.renameDefaultProject(name),
    );
  }

  /// [project] umbenennen bzw. – ohne – ein neues anlegen. Mit
  /// Projektfarben ist für ein neues die automatisch vergebene Farbe
  /// vorausgewählt.
  Future<void> _edit(BuildContext context, Project? project) {
    final state = context.read<AppState>();
    final data = state.data;
    final color = !data.settings.projectColors
        ? null
        : project != null
            ? data.projectColorIndex(project.id)
            : data.nextProjectColor();
    // Einmal vergeben: Ein zweiter Klick legt kein zweites Projekt an.
    final id = project?.id ?? newId();
    return _askName(
      context,
      title: project == null
          ? 'Neues Projekt'
          : color == null
              ? 'Projekt umbenennen'
              : 'Projekt bearbeiten',
      initial: project?.name ?? '',
      color: color,
      save: (name, color) =>
          state.upsertProject(Project(id: id, name: name), color: color),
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

/// Fragt einen Projektnamen ab – mit [color] (Platz in der Palette) auch die
/// Farbe. [save] speichert beides und gibt eine Fehlermeldung zurück, falls
/// der Name nicht passt – dann bleibt der Dialog offen.
Future<void> _askName(
  BuildContext context, {
  required String title,
  required String initial,
  required Future<String?> Function(String name, int? color) save,
  int? color,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _NameDialog(
          title: title, initial: initial, color: color, save: save),
    );

class _NameDialog extends StatefulWidget {
  const _NameDialog(
      {required this.title,
      required this.initial,
      required this.save,
      this.color});

  final String title;
  final String initial;
  final int? color;
  final Future<String?> Function(String name, int? color) save;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  late int? _color = widget.color;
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
    if (name == widget.initial && name.isNotEmpty && _color == widget.color) {
      Navigator.pop(context);
      return;
    }
    setState(() => _saving = true);
    final error = await widget.save(name, _color);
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
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: maxProjectNameLength,
              textCapitalization: TextCapitalization.sentences,
              decoration:
                  InputDecoration(labelText: 'Name', errorText: _error),
              // Statt onSubmitted: Das Feld behält so den Fokus, falls der
              // Name nicht passt und korrigiert werden muss.
              onEditingComplete: _submit,
            ),
            if (_color case final color?) ...[
              const SizedBox(height: 8),
              Text('Farbe', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 4),
              ProjectColorPicker(
                value: color,
                onChanged: (c) => setState(() => _color = c),
              ),
            ],
          ],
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
