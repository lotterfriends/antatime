import 'package:flutter/material.dart';

import '../project_budget.dart';

/// Stand eines Stundenbudgets: „32 von 40 Stunden verbraucht“ mit Balken;
/// ist es fast verbraucht oder überschritten, steht der Hinweis darunter.
class ProjectBudgetInfo extends StatelessWidget {
  const ProjectBudgetInfo({super.key, required this.status});

  final BudgetStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hint = status.hint;
    final color =
        status.near ? theme.colorScheme.error : theme.colorScheme.primary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(status.text,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 4),
        // Der Text darüber sagt dasselbe.
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: status.fraction,
            color: color,
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        if (hint != null) ...[
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(hint,
                    style:
                        theme.textTheme.bodyMedium?.copyWith(color: color)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
