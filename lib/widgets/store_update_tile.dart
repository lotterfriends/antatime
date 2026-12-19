import 'package:flutter/material.dart';

import '../update/store_update.dart';
import 'value_tile.dart';

/// Einstellungen → Über AnTaTime in der Play-Store-Variante: Hinweis auf eine
/// neuere Version mit dem Weg zum Aktualisieren (siehe [StoreUpdateService]).
class StoreUpdateTile extends StatelessWidget {
  const StoreUpdateTile({super.key, this.service});

  /// Für Tests; sonst [StoreUpdateService.instance].
  final StoreUpdateService? service;

  @override
  Widget build(BuildContext context) {
    final updates = service ?? StoreUpdateService.instance;
    return ValueTile(
      leading: const Icon(Icons.system_update_alt),
      title: const Text('Neue Version verfügbar'),
      subtitle: const Text('Im Play Store steht eine neuere Version von '
          'AnTaTime bereit. Erfasste Zeiten und Einstellungen bleiben '
          'erhalten.'),
      trailing: FilledButton(
        onPressed: updates.update,
        child: const Text('Aktualisieren'),
      ),
    );
  }
}
