import 'package:flutter/material.dart';

import '../models.dart';
import 'project_color.dart';

/// Auswahl im Dialog von [pickProject]; [id] `null` = Standardprojekt.
class ProjectChoice {
  const ProjectChoice(this.id, {this.start = false});
  final String? id;

  /// Über das Play-Symbol gewählt: gleich in diesem Projekt starten (nur
  /// mit `canStart`, siehe [pickProject]).
  final bool start;
}

/// Wert des Standardprojekts in Auswahllisten (die mit `null` „nichts
/// gewählt“ meinen).
const defaultProjectValue = '';

/// Lässt ein Projekt aus [data] wählen; [current] ist vorausgewählt (`null`
/// = Standardprojekt). Gibt `null` zurück, wenn abgebrochen wurde.
/// Archivierte Projekte stehen nicht zur Wahl – außer [current].
///
/// Mit [canStart] (die Arbeitszeit läuft nicht) hat jedes Projekt ein
/// Play-Symbol, das den Dialog mit [ProjectChoice.start] schließt; ein Tipp
/// auf die Zeile wählt weiterhin nur aus.
Future<ProjectChoice?> pickProject(
  BuildContext context,
  AppData data, {
  required String title,
  String? current,
  bool canStart = false,
}) {
  final selected = data.projectById(current)?.id ?? defaultProjectValue;
  // Neben der Zeile statt als deren `secondary`: Die Zeile fasst ihre
  // Semantik zusammen, der Knopf wäre für Bildschirmleser nicht einzeln
  // bedienbar.
  Widget withStart(BuildContext c, String? id, Widget tile) => !canStart
      ? tile
      : Row(
          children: [
            Expanded(child: tile),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: IconButton(
                icon: const Icon(Icons.play_arrow),
                tooltip: 'Starten in ${data.projectName(id)}',
                onPressed: () =>
                    Navigator.pop(c, ProjectChoice(id, start: true)),
              ),
            ),
          ],
        );
  return showDialog<ProjectChoice>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text(title),
      children: [
        RadioGroup<String>(
          groupValue: selected,
          // `null`: der schon markierte Eintrag wurde angetippt (siehe
          // `toggleable`) – auch das ist eine Wahl und schließt den Dialog.
          onChanged: (v) {
            final id = v ?? selected;
            Navigator.pop(
                c, ProjectChoice(id == defaultProjectValue ? null : id));
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              withStart(
                c,
                null,
                RadioListTile<String>(
                  value: defaultProjectValue,
                  toggleable: true,
                  title: ProjectLabel(data: data, id: null),
                  subtitle: const Text('Standardprojekt'),
                ),
              ),
              // Feine Linie zwischen den Zeilen: So bleibt erkennbar, welcher
              // Name zu welchem Auswahlkreis und Play-Symbol gehört. Projekte
              // einer Gruppe stehen unter deren Namen.
              for (final section in data.projectSections(keep: selected)) ...[
                if (section.group case final g?) ...[
                  const Divider(height: 1, indent: 24, endIndent: 24),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(
                      padding:
                          const EdgeInsetsDirectional.fromSTEB(24, 12, 24, 4),
                      child: Semantics(
                        header: true,
                        child: Text(g.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(c).textTheme.labelLarge?.copyWith(
                                color: Theme.of(c).colorScheme.primary)),
                      ),
                    ),
                  ),
                ],
                for (final (i, p) in section.projects.indexed) ...[
                  if (section.group == null || i > 0)
                    const Divider(height: 1, indent: 24, endIndent: 24),
                  withStart(
                    c,
                    p.id,
                    RadioListTile<String>(
                        value: p.id,
                        toggleable: true,
                        title: ProjectLabel(data: data, id: p.id)),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// Zeigt das Projekt [name] als antippbares Feld (Startseite) – mit [color]
/// als Farbpunkt statt des Ordner-Symbols.
class ProjectChip extends StatelessWidget {
  const ProjectChip({
    super.key,
    required this.name,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  final Color? color;
  final String name;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ActionChip(
        avatar: color == null
            ? const Icon(Icons.folder_outlined, size: 18)
            : Center(child: ProjectDot(color: color!, size: 12)),
        label: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        tooltip: tooltip,
        onPressed: onPressed,
      );
}
