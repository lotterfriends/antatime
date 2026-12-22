import 'package:flutter/material.dart';

import '../finish_time.dart';
import '../format.dart';
import 'day_bars.dart';

/// Vorschau des Feierabends, wenn das Guthaben des Stundenkontos heute
/// aufgebraucht wird: Uhrzeit, wie viel früher das ist, und ein Balken vom
/// Arbeitsbeginn bis zum regulären Feierabend. Blendet sich mit [preview]
/// ein und – bei `null` – wieder aus.
class FinishPreviewReveal extends StatelessWidget {
  const FinishPreviewReveal({super.key, required this.preview});

  final FinishPreview? preview;

  @override
  Widget build(BuildContext context) {
    final p = preview;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 500),
      switchInCurve: Curves.easeInOutCubic,
      switchOutCurve: Curves.easeInOutCubic,
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.topCenter,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: p == null
          ? const SizedBox(width: double.infinity)
          : FinishPreviewTile(p),
    );
  }
}

class FinishPreviewTile extends StatelessWidget {
  const FinishPreviewTile(this.preview, {super.key});

  final FinishPreview preview;

  static DateTime _minute(DateTime t) =>
      DateTime(t.year, t.month, t.day, t.hour, t.minute);

  String get _title => !preview.reached
      ? 'Feierabend um ${formatTime(preview.at)} Uhr'
      : preview.started
          ? 'Feierabend ab sofort möglich'
          : 'Guthaben reicht für den ganzen Tag';

  String get _detail {
    final regular = preview.regular;
    final left = preview.left;
    if (left != null) {
      return 'Danach bleiben ${formatDuration(left)} h auf dem Stundenkonto';
    }
    // Aus den angezeigten Uhrzeiten, damit die Rechnung aufgeht.
    final earlier = _minute(regular!).difference(_minute(preview.at));
    return '${formatDuration(earlier)} h früher als ${formatTime(regular)} Uhr'
        '${preview.running ? '' : preview.started ? ', wenn du jetzt weiterarbeitest' : ', wenn du jetzt startest'}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = overtimeColor(theme);
    final regular = preview.regular;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.home_outlined, color: color),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_title, style: theme.textTheme.titleMedium),
                    Text(_detail,
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
          if (regular != null && (preview.started || !preview.reached))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              // Die Uhrzeiten stehen schon im Text darüber.
              child: ExcludeSemantics(
                child: _FinishBar(preview, regular, color),
              ),
            ),
        ],
      ),
    );
  }
}

/// Balken vom Arbeitsbeginn bis zum regulären Feierabend: bisher, noch zu
/// arbeiten (blass) und durch das Guthaben gespart ([saved]).
class _FinishBar extends StatelessWidget {
  const _FinishBar(this.preview, this.regular, this.saved);

  final FinishPreview preview;
  final DateTime regular;
  final Color saved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final style = theme.textTheme.labelSmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final span = regular.difference(preview.start).inSeconds;
    double part(DateTime t) => span <= 0
        ? 0
        : (t.difference(preview.start).inSeconds / span).clamp(0.0, 1.0);
    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      final now = w * part(preview.now);
      final at = w * part(preview.at);
      // Platz einer Uhrzeit unter dem Balken.
      final label = MediaQuery.textScalerOf(context).scale(40);
      Widget segment(double from, double to, Color color) => Positioned(
            left: from,
            width: to - from,
            top: 0,
            bottom: 0,
            child: ColoredBox(color: color),
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              height: 10,
              width: w,
              child: Stack(
                children: [
                  segment(0, now, primary),
                  segment(now, at, primary.withValues(alpha: 0.35)),
                  segment(at, w, saved),
                  // Trennstrich am Feierabend.
                  if (at > 0)
                    segment((at - 1).clamp(0.0, w), (at + 1).clamp(0.0, w),
                        theme.colorScheme.surface),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Stack(
            children: [
              SizedBox(
                width: w,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(formatTime(preview.start), style: style),
                    Text(formatTime(regular), style: style),
                  ],
                ),
              ),
              // Zu nah am Rand stünde sie auf den anderen Uhrzeiten.
              if (at >= 1.5 * label && at <= w - 1.5 * label)
                Positioned(
                  left: at - label / 2,
                  width: label,
                  child: Text(
                    formatTime(preview.at),
                    textAlign: TextAlign.center,
                    style: style?.copyWith(
                        color: theme.colorScheme.onSurface,
                        fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
        ],
      );
    });
  }
}
