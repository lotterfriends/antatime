import 'package:flutter/material.dart';

/// Feld für eine Uhrzeit (oder einen Zeitraum); Antippen öffnet die
/// Auswahl. [small] für längere Werte in kleinerer Schrift.
class TimeField extends StatelessWidget {
  const TimeField({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
    this.small = false,
  });

  final String label;
  final String? value;
  final VoidCallback? onTap;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline)),
                Text(value ?? '–',
                    style: small
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.headlineSmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
