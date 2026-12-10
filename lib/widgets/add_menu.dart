import 'package:flutter/material.dart';

import 'break_editor.dart';
import 'bulk_editor.dart';
import 'session_editor.dart';

/// „Nacherfassen“: der eine Einstieg zum Nacherfassen von Arbeitszeit und
/// Pause – über der Liste des Tages, wo man die Lücke bemerkt. Mit [day]
/// für diesen Tag, sonst für heute (der Tag lässt sich im Dialog ändern).
///
/// Mit [fabHeroTag] als schwebender Knopf für Seiten ohne Tagesliste (der
/// Verlauf) – je Seite eine eigene Kennung, siehe AbsencesScreen.
class AddMenu extends StatelessWidget {
  const AddMenu({super.key, this.day, this.fabHeroTag, this.bulkMonth});

  final DateTime? day;
  final Object? fabHeroTag;

  /// Im Verlauf: der gezeigte Monat. Dann gibt es zusätzlich „Mehrere
  /// Tage“ (siehe [showBulkEditor]).
  final DateTime? bulkMonth;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          leadingIcon: const Icon(Icons.work_outline),
          onPressed: () => showSessionEditor(context, day: day),
          child: const Text('Arbeitszeit'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.coffee_outlined),
          onPressed: () => showBreakEditor(context, day: day),
          child: const Text('Pause'),
        ),
        if (bulkMonth != null)
          MenuItemButton(
            leadingIcon: const Icon(Icons.date_range),
            onPressed: () => showBulkEditor(context, month: bulkMonth),
            child: const Text('Mehrere Tage'),
          ),
      ],
      builder: (context, menu, _) {
        void toggle() => menu.isOpen ? menu.close() : menu.open();
        return fabHeroTag != null
            ? FloatingActionButton.extended(
                heroTag: fabHeroTag,
                onPressed: toggle,
                icon: const Icon(Icons.add),
                label: const Text('Nacherfassen'),
              )
            : TextButton.icon(
                onPressed: toggle,
                icon: const Icon(Icons.add),
                label: const Text('Nacherfassen'),
              );
      },
    );
  }
}

/// Überschrift über der Liste eines Tages mit [AddMenu] daneben.
class DayListHeader extends StatelessWidget {
  const DayListHeader({super.key, required this.title, this.day});

  final String title;
  final DateTime? day;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
      // Bei großer Schrift untereinander.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          AddMenu(day: day),
        ],
      ),
    );
  }
}
