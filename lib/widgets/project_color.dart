import 'package:flutter/material.dart';

import '../models.dart';

/// Namen der Projektfarben (für Tooltips und Bildschirmleser), in der
/// Reihenfolge der Palette. Aufeinanderfolgende Plätze liegen im Farbkreis
/// weit auseinander – so unterscheiden sich schon die ersten automatisch
/// vergebenen Farben deutlich (siehe [AppData.nextProjectColor]).
const projectColorNames = ['Blau', 'Rosa', 'Grün', 'Violett', 'Oliv', 'Magenta'];

// Die Palette passt zum Farbschema der App (Material 3, aus Türkis erzeugt):
// dieselbe Helligkeit und Sättigung wie dessen Grundfarbe (HCT-Ton 40 hell
// bzw. 80 dunkel, Chroma 48), nur der Farbton wechselt. Damit sind alle
// Farben gleich gewichtig und haben genug Kontrast zum Hintergrund.
// Ausgespart sind die Töne mit fester Bedeutung: Türkis (Grundfarbe der App
// und Standardprojekt), Orange und Gelb (Überstunden) und Rot (Fehler,
// Pause-Knopf). Sechs Farben, weil sich mehr bei gleicher Helligkeit nicht
// mehr sicher auseinanderhalten lassen; danach wiederholen sie sich.
// Je Farbe drei Schattierungen (erste Zeile = Grundton): Projekte einer
// Gruppe teilen sich den Farbton und unterscheiden sich in der Helligkeit
// (HCT-Ton 40/54/26 hell bzw. 80/62/50 dunkel) – alle noch mit genug
// Kontrast zum Hintergrund.
const _light = [
  [
    Color(0xFF0B61A4),
    Color(0xFF9A4059),
    Color(0xFF346A22),
    Color(0xFF6251A6),
    Color(0xFF636100),
    Color(0xFF87458A),
  ],
  [
    Color(0xFF4284CA),
    Color(0xFFC5627B),
    Color(0xFF578F42),
    Color(0xFF8575CC),
    Color(0xFF878511),
    Color(0xFFAE68B0),
  ],
  [
    Color(0xFF003F6F),
    Color(0xFF701F39),
    Color(0xFF114801),
    Color(0xFF402F82),
    Color(0xFF414000),
    Color(0xFF612367),
  ],
];
const _dark = [
  [
    Color(0xFFA0C9FF),
    Color(0xFFFFB1C2),
    Color(0xFF9AD680),
    Color(0xFFCBBEFF),
    Color(0xFFCECB56),
    Color(0xFFFAACF9),
  ],
  [
    Color(0xFF5999E0),
    Color(0xFFDE7690),
    Color(0xFF6BA454),
    Color(0xFF9A89E2),
    Color(0xFF9C9A28),
    Color(0xFFC57CC6),
  ],
  [
    Color(0xFF357ABF),
    Color(0xFFB85871),
    Color(0xFF4D8439),
    Color(0xFF7B6AC1),
    Color(0xFF7D7B00),
    Color(0xFFA25EA5),
  ],
];

/// Farbe des Platzes [index] der Palette im hellen bzw. dunklen Farbschema
/// – mit [shade] eine ihrer Schattierungen (0 = Grundton).
Color projectPaletteColor(int index, Brightness brightness, [int shade = 0]) =>
    (brightness == Brightness.dark ? _dark : _light)[shade % projectShadeCount]
        [index % projectColorCount];

/// Farbe des Projekts [id]; das Standardprojekt (`null`, auch ein gelöschtes
/// Projekt) trägt die Grundfarbe der App.
Color projectColor(ThemeData theme, AppData data, String? id) =>
    switch (data.projectColorIndex(id)) {
      final i? =>
        projectPaletteColor(i, theme.brightness, data.projectShade(id)),
      null => theme.colorScheme.primary,
    };

/// Farbe der Gruppe [group] (ihr Grundton).
Color groupColor(ThemeData theme, AppData data, ProjectGroup group) =>
    projectPaletteColor(data.groupColorIndex(group), theme.brightness);

/// Farbpunkt eines Projekts. Reine Zierde neben dem Namen – Bildschirmleser
/// übergehen ihn, und ohne Farbsehen bleibt der Name.
class ProjectDot extends StatelessWidget {
  const ProjectDot({super.key, required this.color, this.size = 10});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      );
}

/// Name des Projekts [id] – mit Farbpunkt davor, wenn Projektfarben
/// angezeigt werden ([AppData.showProjectColors]). Überall, wo ein Projekt
/// genannt wird, dieselbe Darstellung. Mit [showGroup] steht die Gruppe
/// davor („Kunde A · Webshop“) – für Auswahllisten ohne
/// Gruppen-Überschriften.
class ProjectLabel extends StatelessWidget {
  const ProjectLabel(
      {super.key, required this.data, required this.id, this.showGroup = false});

  final AppData data;
  final String? id;
  final bool showGroup;

  @override
  Widget build(BuildContext context) {
    final group = showGroup ? data.groupOf(id) : null;
    final name = Text(
        '${group == null ? '' : '${group.name} · '}${data.projectName(id)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis);
    if (!data.showProjectColors) return name;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ProjectDot(color: projectColor(Theme.of(context), data, id)),
        const SizedBox(width: 8),
        Flexible(child: name),
      ],
    );
  }
}

/// Auswahl einer Projektfarbe: ein Kreis je Platz der Palette, der gewählte
/// mit Haken.
class ProjectColorPicker extends StatelessWidget {
  const ProjectColorPicker(
      {super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      children: [
        for (var i = 0; i < projectColorCount; i++)
          _swatch(theme, i, projectPaletteColor(i, theme.brightness)),
      ],
    );
  }

  Widget _swatch(ThemeData theme, int i, Color color) {
    final selected = i == value;
    return Semantics(
      button: true,
      selected: selected,
      label: projectColorNames[i],
      // Die Tipp-Aktion hier nennen: `excludeSemantics` blendet die des
      // InkResponse darunter aus.
      onTap: () => onChanged(i),
      excludeSemantics: true,
      child: Tooltip(
        message: projectColorNames[i],
        child: InkResponse(
          onTap: () => onChanged(i),
          radius: 22,
          // 44 px Tippfläche um den 28 px großen Kreis.
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: selected
                    ? Border.all(
                        color: theme.colorScheme.onSurface,
                        width: 2,
                        strokeAlign: BorderSide.strokeAlignOutside)
                    : null,
              ),
              child: selected
                  ? Icon(Icons.check, size: 18, color: theme.colorScheme.surface)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
