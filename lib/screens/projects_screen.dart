import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import '../project_budget.dart';
import '../widgets/project_budget.dart';
import '../widgets/project_color.dart';
import 'project_options.dart';
import 'settings/settings_common.dart';

/// Alles zu Projekten (Einstellungen → Projekte), in zwei Reitern:
///
///  * „Projekte“: anlegen, bearbeiten, sortieren, archivieren und löschen.
///    Das Standardprojekt steht oben; es lässt sich nur umbenennen. Darunter
///    die Projekte ohne Gruppe, dann je Gruppe ein Abschnitt, zuletzt –
///    eingeklappt – die archivierten. Ein Tipp auf eine Zeile bearbeitet
///    sie (Name, Gruppe, Farbe); seltenere Aktionen stehen im Menü der
///    Zeile, damit sie ruhig bleibt.
///  * „Optionen“: Projektfarben und die Vorauswahl beim Start
///    ([ProjectOptions]).
class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key});

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 2, vsync: this)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Anlegen gibt es nur im Reiter „Projekte“.
    final list = _tabs.index == 0;
    final grouping = context
        .select((AppState s) => s.data.settings.projectGrouping);
    // Ausgeschaltet (z. B. über die Suche geöffnet oder auf breiten
    // Bildschirmen daneben ausgeschaltet): nur der Weg zum Einschalten.
    if (!context.select((AppState s) => s.data.settings.projectBooking)) {
      return const _ProjectsOff();
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Projekte'),
        actions: [
          if (list && grouping)
            IconButton(
              tooltip: 'Neue Gruppe',
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: () => _editGroup(context, null),
            ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [Tab(text: 'Projekte'), Tab(text: 'Optionen')],
        ),
      ),
      floatingActionButton: !list
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _editProject(context, null),
              icon: const Icon(Icons.add),
              label: const Text('Projekt'),
            ),
      body: TabBarView(
        controller: _tabs,
        children: const [_ProjectList(), ProjectOptions()],
      ),
    );
  }
}

/// Projekte sind aus: kurze Erklärung und Knopf zum Einschalten.
class _ProjectsOff extends StatelessWidget {
  const _ProjectsOff();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Projekte')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.folder_off_outlined,
                    size: 48, color: theme.colorScheme.outline),
                const SizedBox(height: 16),
                Text('Projekte sind ausgeschaltet',
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                const Text(
                  'Eingeschaltet wählst du beim Start ein Projekt – ohne '
                  'Auswahl zählt die Zeit zum Standardprojekt.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  icon: const Icon(Icons.folder_outlined),
                  label: const Text('Auf Projekte buchen'),
                  onPressed: () =>
                      changeSettings(context, (x) => x.projectBooking = true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _ProjectAction { edit, archive, restore, delete }

class _ProjectList extends StatelessWidget {
  const _ProjectList();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final data = state.data;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium
        ?.copyWith(color: theme.colorScheme.outline);
    final archived = data.archivedProjectList;
    final usage = data.projects.any((p) => data.budgetOf(p.id) != null)
        ? state.usageByProject
        : const <String?, Duration>{};
    Widget? budgetInfo(Project p) =>
        switch (budgetStatus(data, p.id, usage)) {
          final status? => Padding(
              padding: const EdgeInsets.only(top: 4),
              child: ProjectBudgetInfo(status: status),
            ),
          null => null,
        };
    final sections = data.projectSections(empty: true);
    // Eine einzige Sortierliste über alle Abschnitte: Am Griff (Maus und
    // Touch) zieht man ein Projekt an einen anderen Platz – auch in eine
    // andere Gruppe: Es gehört danach zu der Überschrift, unter der es
    // liegt. Überschriften sind Zeilen der Liste, aber ohne Griff.
    final grouped = data.groups.isNotEmpty;
    final rows = <({ProjectGroup? group, Project? project})>[
      for (final section in sections) ...[
        if (grouped) (group: section.group, project: null),
        for (final p in section.projects) (group: section.group, project: p),
      ],
    ];
    final count = data.activeProjects.length;
    void move(int from, int to) {
      final p = rows[from].project;
      if (p == null) return;
      final rest = [...rows]..removeAt(from);
      // Die Gruppe: die der Zeile darüber; ganz oben ohne Gruppe.
      final group = to > 0 && to <= rest.length ? rest[to - 1].group : null;
      // Vor das Projekt, das im selben Abschnitt folgt – sonst ans Ende.
      // Ganz oben folgt die Überschrift „Ohne Gruppe“: dann vor deren
      // erstes Projekt.
      var at = to;
      if (at >= 0 &&
          at < rest.length &&
          rest[at].project == null &&
          rest[at].group?.id == group?.id) {
        at++;
      }
      final next = at >= 0 && at < rest.length ? rest[at] : null;
      state.moveProjectTo(p.id,
          groupId: group?.id,
          before: next != null && next.group?.id == group?.id
              ? next.project?.id
              : null);
    }

    // Für Bildschirmleser: Verschieben als Aktionen der Zeile (am Griff
    // ziehen geht dort nicht). Eine Zeile weiter kann auch die nächste
    // Gruppe sein.
    final first = grouped ? 1 : 0;
    Map<CustomSemanticsAction, VoidCallback> moveActions(int i) => {
          if (i > first)
            const CustomSemanticsAction(label: 'Nach oben verschieben'): () =>
                move(i, i - 1),
          if (i < rows.length - 1)
            const CustomSemanticsAction(label: 'Nach unten verschieben'): () =>
                move(i, i + 1),
        };

    return CustomScrollView(
      slivers: [
        SliverList.list(children: [
          ListTile(
            leading: Icon(Icons.folder_special_outlined,
                color: theme.colorScheme.primary),
            title: Text(data.projectName(null)),
            subtitle: const Text(
                'Standardprojekt – für Arbeitszeiten ohne gewähltes Projekt'),
            onTap: () => _renameDefault(context),
          ),
          const Divider(height: 1),
          if (count == 0 && !grouped)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                  archived.isEmpty
                      ? 'Noch keine weiteren Projekte.'
                      : 'Keine weiteren aktiven Projekte.',
                  style: muted),
            ),
        ]),
        SliverReorderableList(
          itemCount: rows.length,
          onReorderItem: move,
          // Die gezogene Zeile schwebt außerhalb der Liste und braucht dort
          // ihr eigenes Material.
          proxyDecorator: (child, _, _) =>
              Material(elevation: 4, child: child),
          itemBuilder: (context, i) {
            final row = rows[i];
            final p = row.project;
            if (p == null) {
              final g = row.group;
              final empty = i + 1 >= rows.length || rows[i + 1].project == null;
              return Column(
                key: ValueKey('g:${g?.id}'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (g != null)
                    _GroupHeader(group: g)
                  else
                    const _NoGroupHeader(),
                  if (empty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Text(
                          g != null
                              ? 'Noch leer – ein Projekt hierher ziehen oder '
                                  'die Gruppe beim Bearbeiten wählen.'
                              : 'Alle Projekte stehen in einer Gruppe.',
                          style: muted),
                    ),
                ],
              );
            }
            return Material(
              key: ValueKey(p.id),
              type: MaterialType.transparency,
              child: Semantics(
                customSemanticsActions: moveActions(i),
                child: ListTile(
                leading: count < 2 && !grouped
                    ? const Icon(Icons.folder_outlined)
                    : ReorderableDragStartListener(
                        index: i,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: Tooltip(
                            message: grouped
                                ? 'Ziehen zum Sortieren oder in eine '
                                    'andere Gruppe'
                                : 'Ziehen zum Sortieren',
                            child: const Icon(Icons.drag_indicator),
                          ),
                        ),
                      ),
                title: ProjectLabel(data: data, id: p.id),
                subtitle: budgetInfo(p),
                trailing: _ProjectMenu(project: p, archived: false),
                onTap: () => _editProject(context, p),
              )),
            );
          },
        ),
        // Archivierte: abgeschlossen, stehen nirgends mehr zur Wahl – hier
        // eingeklappt, damit sie die Liste nicht verlängern.
        if (archived.isNotEmpty)
          SliverList.list(children: [
            const Divider(height: 1),
            ExpansionTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: Text('Archiviert (${archived.length})'),
              shape: const Border(),
              children: [
                for (final p in archived)
                  ListTile(
                    leading: const SizedBox(width: 24),
                    title: ProjectLabel(data: data, id: p.id),
                    subtitle: switch ((data.groupOf(p.id), budgetInfo(p))) {
                      (final g?, final info?) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [Text(g.name), info],
                        ),
                      (final g?, null) => Text(g.name),
                      (null, final info) => info,
                    },
                    textColor: theme.colorScheme.onSurfaceVariant,
                    trailing: _ProjectMenu(project: p, archived: true),
                    onTap: () => _editProject(context, p),
                  ),
              ],
            ),
          ]),
        // Platz für den Knopf „Projekt“.
        const SliverPadding(padding: EdgeInsets.only(bottom: 88)),
      ],
    );
  }
}

/// Überschrift der Projekte ohne Gruppe – nur, wenn es Gruppen gibt.
class _NoGroupHeader extends StatelessWidget {
  const _NoGroupHeader();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 20, 12, 12),
      child: Semantics(
        header: true,
        child: Text('Ohne Gruppe',
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ),
    );
  }
}

/// Überschrift eines Gruppen-Abschnitts mit Menü (bearbeiten, auflösen).
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.group});

  final ProjectGroup group;

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppState>().data;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 0),
      child: Row(
        children: [
          if (data.settings.projectColors) ...[
            ProjectDot(color: groupColor(theme, data, group)),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Semantics(
              header: true,
              child: Text(group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: theme.colorScheme.primary)),
            ),
          ),
          PopupMenuButton<bool>(
            tooltip: 'Gruppe „${group.name}“',
            onSelected: (edit) =>
                edit ? _editGroup(context, group) : _deleteGroup(context, group),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: true,
                child: ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Gruppe bearbeiten')),
              ),
              PopupMenuItem(
                value: false,
                child: ListTile(
                    leading: Icon(Icons.folder_off_outlined),
                    title: Text('Gruppe auflösen')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Menü einer Projektzeile: die selteneren Aktionen hinter einem Knopf
/// statt als Reihe von Symbolen.
class _ProjectMenu extends StatelessWidget {
  const _ProjectMenu({required this.project, required this.archived});

  final Project project;
  final bool archived;

  @override
  Widget build(BuildContext context) => PopupMenuButton<_ProjectAction>(
        tooltip: 'Aktionen für „${project.name}“',
        onSelected: (a) => switch (a) {
          _ProjectAction.edit => _editProject(context, project),
          _ProjectAction.archive => _archive(context, project),
          _ProjectAction.restore =>
            context.read<AppState>().setProjectArchived(project.id, false),
          _ProjectAction.delete => _delete(context, project),
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: _ProjectAction.edit,
            child: ListTile(
                leading: Icon(Icons.edit_outlined), title: Text('Bearbeiten')),
          ),
          archived
              ? const PopupMenuItem(
                  value: _ProjectAction.restore,
                  child: ListTile(
                      leading: Icon(Icons.unarchive_outlined),
                      title: Text('Zurückholen')),
                )
              : const PopupMenuItem(
                  value: _ProjectAction.archive,
                  child: ListTile(
                      leading: Icon(Icons.archive_outlined),
                      title: Text('Archivieren')),
                ),
          const PopupMenuItem(
            value: _ProjectAction.delete,
            child: ListTile(
                leading: Icon(Icons.delete_outline), title: Text('Löschen')),
          ),
        ],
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
  return _showEditDialog(
    context,
    title: 'Standardprojekt umbenennen',
    initial: state.data.projectName(null),
    save: (name, _, _, _) => state.renameDefaultProject(name),
  );
}

/// [project] bearbeiten (Name, Gruppe, Budget, Farbe) bzw. – ohne – ein neues
/// anlegen. Mit Projektfarben ist für ein neues die automatisch vergebene
/// Farbe vorausgewählt; in einer Gruppe gilt deren Farbe.
Future<void> _editProject(BuildContext context, Project? project) {
  final state = context.read<AppState>();
  final data = state.data;
  // Einmal vergeben: Ein zweiter Klick legt kein zweites Projekt an.
  final id = project?.id ?? newId();
  final groups = data.groups;
  // Vorausgewählt ist die eigene Farbe, wie sie (ohne Gruppe) angezeigt
  // wird – auch die Ersatzfarbe eines Projekts ohne gespeicherte Farbe.
  final initialColor = !data.settings.projectColors
      ? null
      : project == null
          ? data.nextProjectColor(except: id)
          : data.settings.projectColorMap[id] ?? fallbackProjectColor(id);
  // Ausgeschaltet fehlt das Feld; ein gespeichertes Budget bleibt stehen.
  final initialBudget = data.settings.projectBudgets[id];
  return _showEditDialog(
    context,
    title: project == null ? 'Neues Projekt' : 'Projekt bearbeiten',
    initial: project?.name ?? '',
    color: initialColor,
    groups: groups,
    group: data.groupOf(id)?.id,
    withBudget: data.settings.projectBudgeting,
    budget: initialBudget,
    save: (name, color, group, budget) async {
      // Die Farbe nur speichern, wenn sie gewählt wurde: Umbenennen allein
      // ändert sie nicht.
      final error = await state.upsertProject(Project(id: id, name: name),
          color: group == null && (project == null || color != initialColor)
              ? color
              : null);
      if (error == null && groups.isNotEmpty) {
        await state.setProjectGroup(id, group);
      }
      if (error == null && budget != initialBudget) {
        await state.setProjectBudget(id, budget);
      }
      return error;
    },
  );
}

/// [group] bearbeiten (Name, Farbe) bzw. – ohne – eine neue anlegen.
Future<void> _editGroup(BuildContext context, ProjectGroup? group) {
  final state = context.read<AppState>();
  final data = state.data;
  final id = group?.id ?? newId();
  final initialColor = !data.settings.projectColors
      ? null
      : group == null
          ? data.nextProjectColor(except: id)
          : data.groupColorIndex(group);
  return _showEditDialog(
    context,
    title: group == null ? 'Neue Gruppe' : 'Gruppe bearbeiten',
    hint: group == null
        ? 'Fasst Projekte zusammen, z. B. je Kunde. Die Gruppe wählt man '
            'beim Bearbeiten eines Projekts.'
        : null,
    initial: group?.name ?? '',
    color: initialColor,
    save: (name, color, _, _) => state.upsertGroup(
        ProjectGroup(id: id, name: name),
        color: group == null || color != initialColor ? color : null),
  );
}

/// Löst [group] auf; die Projekte bleiben. Gefragt wird nur, wenn sie
/// Projekte enthält.
Future<void> _deleteGroup(BuildContext context, ProjectGroup group) async {
  final state = context.read<AppState>();
  final n = state.data.projects
      .where((p) => state.data.groupOf(p.id)?.id == group.id)
      .length;
  if (n > 0) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Gruppe „${group.name}“ auflösen?'),
        content: Text('${n == 1 ? 'Ihr Projekt bleibt' : 'Ihre $n Projekte bleiben'} '
            'samt Arbeitszeiten erhalten und ${n == 1 ? 'steht' : 'stehen'} '
            'danach ohne Gruppe.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Auflösen')),
        ],
      ),
    );
    if (ok != true) return;
  }
  await state.deleteGroup(group.id);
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

/// Dialog für den Namen eines Projekts oder einer Gruppe – mit [color]
/// (Platz in der Palette) auch die Farbe, mit [groups] die Gruppe des
/// Projekts ([group] = bisherige), mit [withBudget] das Stundenbudget
/// ([budget] = bisheriges, in Minuten). [save] speichert alles und gibt eine
/// Fehlermeldung zurück, falls der Name nicht passt – dann bleibt der Dialog
/// offen.
Future<void> _showEditDialog(
  BuildContext context, {
  required String title,
  required String initial,
  required Future<String?> Function(
          String name, int? color, String? group, int? budget)
      save,
  String? hint,
  int? color,
  List<ProjectGroup> groups = const [],
  String? group,
  bool withBudget = false,
  int? budget,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _EditDialog(
          title: title,
          hint: hint,
          initial: initial,
          color: color,
          groups: groups,
          group: group,
          withBudget: withBudget,
          budget: budget,
          save: save),
    );

class _EditDialog extends StatefulWidget {
  const _EditDialog({
    required this.title,
    required this.initial,
    required this.save,
    required this.groups,
    required this.withBudget,
    this.budget,
    this.hint,
    this.color,
    this.group,
  });

  final String title;
  final String? hint;
  final String initial;
  final int? color;
  final List<ProjectGroup> groups;
  final String? group;
  final bool withBudget;
  final int? budget;
  final Future<String?> Function(
      String name, int? color, String? group, int? budget) save;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  /// Wert von „Keine Gruppe“ in der Auswahl (die mit `null` „nichts
  /// gewählt“ meint).
  static const _noGroup = '';

  late final _controller = TextEditingController(text: widget.initial);
  late final _budgetController = TextEditingController(
      text: switch (widget.budget) {
    final m? => formatBudgetHours(Duration(minutes: m)),
    null => '',
  });
  String? _budgetError;
  late int? _color = widget.color;
  late String? _group = widget.group;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    _budgetController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final name = _controller.text.trim();
    // Leer oder 0: kein Budget.
    final minutes = parseHoursToMinutes(_budgetController.text);
    if (minutes == null || minutes < 0 || minutes > maxProjectBudgetMinutes) {
      setState(() => _budgetError = 'Stunden eingeben, z. B. 40 oder 37:30.');
      return;
    }
    final budget = minutes == 0 ? null : minutes;
    if (name == widget.initial &&
        budget == widget.budget &&
        name.isNotEmpty &&
        _color == widget.color &&
        _group == widget.group) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = true;
      _budgetError = null;
    });
    final error = await widget.save(name, _color, _group, budget);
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.title),
      // Auf breiten Fenstern nicht über die ganze Breite.
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.hint case final hint?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(hint, style: theme.textTheme.bodyMedium),
                ),
              TextField(
                controller: _controller,
                autofocus: true,
                maxLength: maxProjectNameLength,
                textCapitalization: TextCapitalization.sentences,
                decoration:
                    InputDecoration(labelText: 'Name', errorText: _error),
                // Statt onSubmitted: Das Feld behält so den Fokus, falls
                // der Name nicht passt und korrigiert werden muss.
                onEditingComplete: _submit,
              ),
              if (widget.groups.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: _group ?? _noGroup,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Gruppe'),
                  items: [
                    const DropdownMenuItem(
                        value: _noGroup, child: Text('Keine Gruppe')),
                    for (final g in widget.groups)
                      DropdownMenuItem(
                        value: g.id,
                        child: Text(g.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) =>
                      setState(() => _group = v == _noGroup ? null : v),
                ),
              if (widget.withBudget)
                TextField(
                  controller: _budgetController,
                  keyboardType: TextInputType.datetime,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[0-9:,.]')),
                    LengthLimitingTextInputFormatter(8),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Stundenbudget (optional)',
                    helperText: 'Hinweis, sobald $budgetWarnPercent % '
                        'verbraucht sind',
                    helperMaxLines: 2,
                    suffixText: 'h',
                    errorText: _budgetError,
                  ),
                  onEditingComplete: _submit,
                ),
              if (_color case final color?) ...[
                const SizedBox(height: 16),
                Text('Farbe', style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                if (_group == null)
                  ProjectColorPicker(
                    value: color,
                    onChanged: (c) => setState(() => _color = c),
                  )
                else
                  Text(
                      'Wie die Gruppe – als eigene Schattierung ihrer '
                      'Farbe.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
              ],
            ],
          ),
        ),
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
}
