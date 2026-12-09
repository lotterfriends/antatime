import 'package:flutter/material.dart';

import '../models.dart';

/// Auswahl im Dialog von [pickProject]; [id] `null` = Standardprojekt.
class ProjectChoice {
  const ProjectChoice(this.id);
  final String? id;
}

/// Wert des Standardprojekts in Auswahllisten (die mit `null` „nichts
/// gewählt“ meinen).
const defaultProjectValue = '';

/// Lässt ein Projekt aus [data] wählen; [current] ist vorausgewählt (`null`
/// = Standardprojekt). Gibt `null` zurück, wenn abgebrochen wurde.
Future<ProjectChoice?> pickProject(
  BuildContext context,
  AppData data, {
  required String title,
  String? current,
}) {
  final selected = data.projectById(current)?.id ?? defaultProjectValue;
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
              RadioListTile<String>(
                value: defaultProjectValue,
                toggleable: true,
                title: Text(data.projectName(null)),
                subtitle: const Text('Standardprojekt'),
              ),
              for (final p in data.projects)
                RadioListTile<String>(
                    value: p.id, toggleable: true, title: Text(p.name)),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Zeigt das Projekt [name] als antippbares Feld (Startseite).
class ProjectChip extends StatelessWidget {
  const ProjectChip({
    super.key,
    required this.name,
    required this.tooltip,
    required this.onPressed,
  });

  final String name;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ActionChip(
        avatar: const Icon(Icons.folder_outlined, size: 18),
        label: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        tooltip: tooltip,
        onPressed: onPressed,
      );
}
