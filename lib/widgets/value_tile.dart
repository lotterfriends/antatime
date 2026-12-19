import 'package:flutter/material.dart';

/// Ist bei der Breite [width] und der eingestellten Schriftgröße zu wenig
/// Platz für Symbol, Text und Wert nebeneinander? Maßgeblich ist, wie viel
/// Platz in „normal großen“ Zeichen bleibt: ein übliches Handy (360 breit) ab
/// etwa 1,3-facher Schrift.
bool _narrow(BuildContext context, double width) =>
    width / MediaQuery.textScalerOf(context).scale(1) < 300;

/// [ListTile] für Einstellungen, optional mit einem Wert oder Bedienelement
/// rechts ([trailing]).
///
/// Bei groß eingestellter Schrift (bzw. schmalem Fenster) bleibt neben Symbol
/// und Wert kaum Platz für den Text – der Titel bricht dann nach jedem Wort
/// oder mitten im Wort um. Dann entfällt das Symbol ([leading]), und der Wert
/// steht unter Titel und Beschreibung (außer mit [keepTrailing], für kleine
/// Knöpfe).
class ValueTile extends StatelessWidget {
  const ValueTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.keepTrailing = false,
    this.onTap,
    this.enabled = true,
    this.selected = false,
    this.dense,
    this.contentPadding,
  });

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final bool keepTrailing;
  final VoidCallback? onTap;
  final bool enabled;
  final bool selected;
  final bool? dense;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;
    return LayoutBuilder(builder: (context, constraints) {
      final narrow = _narrow(context, constraints.maxWidth);
      final stacked = narrow && trailing != null && !keepTrailing;
      return ListTile(
        leading: narrow ? null : leading,
        title: title,
        subtitle: !stacked
            ? subtitle
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ?subtitle,
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    // Passt selbst der Wert allein nicht in die Zeile (z. B.
                    // drei Knöpfe nebeneinander), wird er verkleinert.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: trailing,
                    ),
                  ),
                ],
              ),
        trailing: stacked ? null : trailing,
        onTap: onTap,
        enabled: enabled,
        selected: selected,
        dense: dense,
        // Ohne Symbol auch ohne dessen Einrückung.
        contentPadding: narrow ? null : contentPadding,
      );
    });
  }
}

/// [SwitchListTile] für Einstellungen: Bei groß eingestellter Schrift
/// entfällt das Symbol ([secondary]), damit der Text Platz hat (siehe
/// [ValueTile]).
///
/// Mit [onTap] hat die eingeschaltete Einstellung Details (z. B. Uhrzeit und
/// Faktor): Ein Tipp auf die Zeile öffnet sie, der Schalter rechts – durch
/// einen Strich abgesetzt – schaltet nur ein und aus.
class SettingSwitchTile extends StatelessWidget {
  const SettingSwitchTile({
    super.key,
    this.secondary,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.onTap,
    this.contentPadding,
  });

  final Widget? secondary;
  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// Öffnet die Details der eingeschalteten Einstellung; `null` = keine.
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => onTap != null && value
            ? ListTile(
                leading:
                    _narrow(context, constraints.maxWidth) ? null : secondary,
                title: title,
                subtitle: subtitle,
                onTap: onTap,
                contentPadding: contentPadding,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 32, child: VerticalDivider()),
                    Switch(value: value, onChanged: onChanged),
                  ],
                ),
              )
            : SwitchListTile(
          secondary:
              _narrow(context, constraints.maxWidth) ? null : secondary,
          title: title,
          subtitle: subtitle,
          value: value,
          onChanged: onChanged,
          contentPadding: contentPadding,
        ),
      );
}
