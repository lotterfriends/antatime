import 'package:flutter/material.dart';

import '../labour_law.dart';

/// Hinweise nach dem Arbeitszeitgesetz eines Tages als Karten (nichts, wenn
/// es keine gibt).
class LabourLawHintCards extends StatelessWidget {
  const LabourLawHintCards({
    super.key,
    required this.hints,
    this.margin = const EdgeInsets.fromLTRB(16, 12, 16, 0),
  });

  final List<LabourLawHint> hints;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    if (hints.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final h in hints)
          Card(
            margin: margin,
            color: theme.colorScheme.errorContainer,
            child: ListTile(
              leading: Icon(labourLawIcon(h.check),
                  color: theme.colorScheme.onErrorContainer),
              title: Text(h.title,
                  style: TextStyle(color: theme.colorScheme.onErrorContainer)),
              subtitle: Text(h.detail,
                  style: TextStyle(color: theme.colorScheme.onErrorContainer)),
            ),
          ),
      ],
    );
  }
}

IconData labourLawIcon(LabourLawCheck check) => switch (check) {
      LabourLawCheck.maxDay => Icons.timer_off_outlined,
      LabourLawCheck.rest => Icons.bedtime_outlined,
      LabourLawCheck.breaks => Icons.free_breakfast_outlined,
    };
