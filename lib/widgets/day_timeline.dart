import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../balance.dart';
import '../format.dart';
import '../models.dart';
import 'break_editor.dart';
import 'day_bars.dart';
import 'session_editor.dart';

/// Liste der Arbeitszeiten eines Tages inkl. Pausen dazwischen.
class DayTimeline extends StatelessWidget {
  const DayTimeline({super.key, required this.stats, required this.now});

  final DayStats stats;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    final sessions = stats.sessions;
    for (var i = 0; i < sessions.length; i++) {
      final s = sessions[i];
      if (i > 0 && sessions[i - 1].end != null) {
        final gap = s.start.difference(sessions[i - 1].end!);
        if (gap >= minBreak) {
          children.add(
            _PauseTile(before: sessions[i - 1], after: s, duration: gap),
          );
        }
      }
      children.add(_SessionTile(session: s, now: now));
    }
    if (children.isEmpty) {
      children.add(
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Keine Arbeitszeiten erfasst.'),
        ),
      );
    }
    return Column(children: [
      if (sessions.isNotEmpty) DayTimeBar(stats: stats, now: now),
      ...children,
    ]);
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session, required this.now});

  final WorkSession session;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final crossesMidnight = s.end != null && dayOf(s.end!) != dayOf(s.start);
    final data = context.watch<AppState>().data;
    final details = [
      if (data.settings.projectBooking) data.projectName(s.projectId),
      if (s.note != null) s.note!,
    ];
    return ListTile(
      leading: Icon(
        s.isRunning ? Icons.timer : Icons.work_outline,
        color: s.isRunning ? Theme.of(context).colorScheme.primary : null,
      ),
      title: Text(
        '${formatTime(s.start)} – ${s.isRunning ? 'läuft' : formatTime(s.end!)}${crossesMidnight ? ' (+1)' : ''}',
      ),
      subtitle: details.isEmpty ? null : Text(details.join('\n')),
      trailing: Text(
        formatDuration(s.durationAt(now)),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      onTap: () => showSessionEditor(context, session: s.copy()),
    );
  }
}

/// Pause zwischen zwei Arbeitszeiten – eine Zeile wie die Arbeitszeiten,
/// nur zurückhaltender. Antippen öffnet sie zum Ändern oder Löschen.
class _PauseTile extends StatelessWidget {
  const _PauseTile({
    required this.before,
    required this.after,
    required this.duration,
  });

  final WorkSession before;
  final WorkSession after;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.outline;
    return ListTile(
      dense: true,
      leading: Icon(Icons.coffee_outlined, color: muted),
      title: Text(
        'Pause ${formatTime(before.end!)} – ${formatTime(after.start)}',
        style: theme.textTheme.bodyMedium?.copyWith(color: muted),
      ),
      trailing: Text(
        formatDuration(duration),
        style: theme.textTheme.titleMedium?.copyWith(color: muted),
      ),
      onTap: () => showBreakEditor(context,
          pause: (before.copy(), after.copy())),
    );
  }
}
