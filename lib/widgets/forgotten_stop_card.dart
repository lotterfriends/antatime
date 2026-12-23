import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../forgotten_stop.dart';
import '../format.dart';
import '../models.dart';

/// Frage auf der Startseite, wenn die Zeit ungewöhnlich lange läuft: mit
/// einem Tipp das vorgeschlagene Ende übernehmen, eine andere Uhrzeit wählen
/// oder weiterlaufen lassen (siehe [forgottenStop]).
class ForgottenStopCard extends StatelessWidget {
  const ForgottenStopCard({super.key});

  Future<void> _finish(
      BuildContext context, WorkSession running, DateTime end) async {
    final messenger = ScaffoldMessenger.of(context);
    final error = await context.read<AppState>().finishAt(running.id, end);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(error ??
              'Arbeitszeit beendet: ${_time(end, DateTime.now())}')));
  }

  Future<void> _pick(BuildContext context, ForgottenStop stop) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(stop.suggestion ?? DateTime.now()),
      helpText: 'Feierabend um',
    );
    if (t == null || !context.mounted) return;
    final start = stop.running.start;
    final end = firstTimeAfter(start, t.hour, t.minute);
    // Erst am nächsten Tag: womöglich war eine Uhrzeit vor dem Beginn
    // gemeint – zeigen, was gebucht würde.
    if (dayOf(end) != dayOf(start) && !end.isAfter(DateTime.now())) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Ende am nächsten Tag?'),
          content: Text('Die laufende Arbeitszeit begann '
              '${formatDate(start)}, ${formatTime(start)} Uhr. Mit dem Ende '
              '${formatDate(end)}, ${formatTime(end)} Uhr dauert sie '
              '${formatDuration(end.difference(start))} h.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Abbrechen')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Übernehmen')),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
    }
    await _finish(context, stop.running, end);
  }

  /// Uhrzeit, mit Datum nur, wenn es nicht der Tag von [ref] ist.
  static String _time(DateTime t, DateTime ref) => dayOf(t) == dayOf(ref)
      ? '${formatTime(t)} Uhr'
      : '${formatDate(t)}, ${formatTime(t)} Uhr';

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final stop = state.forgotten;
    if (stop == null || !stop.dueAt(state.now)) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final suggestion = stop.suggestion;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: Icon(Icons.running_with_errors,
                  color: scheme.onTertiaryContainer),
              title: Text('Feierabend vergessen?',
                  style: TextStyle(color: scheme.onTertiaryContainer)),
              subtitle: Text(
                  'Die Zeit läuft seit ${_time(stop.since, state.now)}.'
                  '${suggestion == null ? '' : ' Tagesstunden erreicht: '
                      '${_time(suggestion, stop.since)}.'}',
                  style: TextStyle(color: scheme.onTertiaryContainer)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (suggestion != null)
                    FilledButton(
                      onPressed: () =>
                          _finish(context, stop.running, suggestion),
                      child: Text('Ende um ${formatTime(suggestion)}'),
                    ),
                  OutlinedButton(
                    onPressed: () => _pick(context, stop),
                    child: Text(
                        suggestion == null ? 'Endzeit wählen' : 'Andere Zeit'),
                  ),
                  TextButton(
                    onPressed: state.snoozeForgotten,
                    child: const Text('Läuft noch'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
