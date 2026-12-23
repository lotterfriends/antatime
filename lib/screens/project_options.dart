import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../format.dart';
import '../models.dart';
import '../widgets/project_color.dart';
import '../widgets/value_tile.dart';

const _weekdayLong = [
  'Montag',
  'Dienstag',
  'Mittwoch',
  'Donnerstag',
  'Freitag',
  'Samstag',
  'Sonntag',
];

/// Optionen zu Projekten (Reiter „Optionen“ unter „Projekte verwalten“):
/// Projektfarben und die Vorauswahl beim Start. Sie stehen hier statt in
/// den Einstellungen, damit dort nur der Schalter und der Weg hierher
/// bleiben.
class ProjectOptions extends StatelessWidget {
  const ProjectOptions({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final data = state.data;
    final s = data.settings;
    final theme = Theme.of(context);
    Widget section(String title) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
          child: Semantics(
            header: true,
            child: Text(title,
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: theme.colorScheme.primary)),
          ),
        );
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        section('Darstellung'),
        SettingSwitchTile(
          secondary: const Icon(Icons.palette_outlined),
          title: const Text('Projektfarben'),
          subtitle: Text(s.projectColors
              ? 'Jedes Projekt hat eine Farbe – zu sehen in der Auswahl, im '
                  'Zeitstrahl und bei den Arbeitszeiten'
                  '${s.projectGrouping ? '. Projekte einer Gruppe tragen Schattierungen derselben Farbe' : ''}'
              : 'Projekte auf einen Blick an ihrer Farbe erkennen – sie '
                  'wird automatisch vergeben'),
          value: s.projectColors,
          onChanged: state.setProjectColors,
        ),
        SettingSwitchTile(
          secondary: const Icon(Icons.folder_copy_outlined),
          title: const Text('Projektgruppen'),
          subtitle: Text(s.projectGrouping
              ? 'Projekte stehen unter ihrer Gruppe, und Berichte gibt es '
                  'auch je Gruppe. Gruppen anlegen im Reiter „Projekte“, '
                  'zuordnen beim Bearbeiten eines Projekts'
              : 'Projekte zusammenfassen, z. B. je Kunde'),
          value: s.projectGrouping,
          onChanged: state.setProjectGrouping,
        ),
        SettingSwitchTile(
          secondary: const Icon(Icons.hourglass_bottom),
          title: const Text('Stundenbudgets'),
          subtitle: Text(s.projectBudgeting
              ? 'Zeigt, wie viel vom Budget verbraucht ist, und meldet sich '
                  'kurz vor dem Limit. Eintragen beim Bearbeiten eines '
                  'Projekts'
              : 'Stunden je Projekt begrenzen, mit Hinweis kurz vor dem '
                  'Limit'),
          value: s.projectBudgeting,
          onChanged: (v) =>
              state.updateSettings((x) => x.projectBudgeting = v),
        ),
        section('Beim Start ohne Auswahl'),
        SettingSwitchTile(
          secondary: const Icon(Icons.replay),
          title: const Text('Nach Pause im letzten Projekt weiter'),
          subtitle: Text(s.resumeLastProject
              ? 'Nach einer Pause ist das letzte Projekt des Tages '
                  'vorausgewählt – nach Feierabend wieder '
                  '„${data.projectName(null)}“'
              : 'Jeder Start beginnt mit „${data.projectName(null)}“'),
          value: s.resumeLastProject,
          onChanged: (v) =>
              state.updateSettings((x) => x.resumeLastProject = v),
        ),
        ValueTile(
          leading: const Icon(Icons.calendar_view_week),
          title: const Text('Standardprojekt je Wochentag'),
          subtitle: Text(data.activeProjects.isEmpty
              ? 'Dafür zuerst Projekte anlegen'
              : _weekdayProjectsSummary(data)),
          enabled: data.activeProjects.isNotEmpty,
          onTap: () => _editWeekdayProjects(context),
        ),
      ],
    );
  }
}

/// Kurzfassung der Standardprojekte je Wochentag, z. B. „Mo: Kunde A · Fr:
/// Angebot“.
String _weekdayProjectsSummary(AppData data) {
  final parts = [
    for (var wd = 1; wd <= 7; wd++)
      if (data.activeProjectById(data.settings.weekdayProjects[wd])
          case final p?)
        '${weekdayShort[wd - 1]}: ${p.name}',
  ];
  return parts.isEmpty
      ? 'An allen Tagen „${data.projectName(null)}“'
      : '${parts.join(' · ')} – sonst „${data.projectName(null)}“';
}

/// Dialog: je Wochentag das Projekt wählen, in dem ein Start ohne Auswahl
/// beginnt.
Future<void> _editWeekdayProjects(BuildContext context) async {
  final data = context.read<AppState>().data;
  const none = '';
  final chosen = {
    for (var wd = 1; wd <= 7; wd++)
      wd: data.activeProjectById(data.settings.weekdayProjects[wd])?.id ??
          none,
  };
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('Standardprojekt je Wochentag'),
        content: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('An diesen Tagen beginnt ein Start ohne Auswahl '
                    'im gewählten Projekt.'),
                const SizedBox(height: 8),
                for (var wd = 1; wd <= 7; wd++)
                  Row(
                    children: [
                      SizedBox(
                          width: 104, child: Text(_weekdayLong[wd - 1])),
                      Expanded(
                        child: DropdownButton<String>(
                          value: chosen[wd],
                          isExpanded: true,
                          items: [
                            DropdownMenuItem(
                              value: none,
                              child: ProjectLabel(data: data, id: null),
                            ),
                            for (final p in data.selectableProjects())
                              DropdownMenuItem(
                                value: p.id,
                                child: ProjectLabel(
                                    data: data, id: p.id, showGroup: true),
                              ),
                          ],
                          onChanged: (v) =>
                              setState(() => chosen[wd] = v ?? none),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('OK')),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  // Ein archiviertes Projekt steht nicht zur Wahl, bleibt aber eingetragen,
  // solange für den Tag nichts anderes gewählt wird – für das Zurückholen.
  await context.read<AppState>().updateSettings((x) => x.weekdayProjects = {
            for (final e in chosen.entries)
              if (e.value != none)
                e.key: e.value
              // Auf dem frisch geladenen Stand, nicht dem vom Öffnen.
              else if (x.weekdayProjects[e.key] case final p?
                  when x.archivedProjects.contains(p))
                e.key: p,
          });
}
