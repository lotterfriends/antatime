import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../balance.dart';
import '../format.dart';

/// Ein Zeitraum (Tag, Woche, Monat) der Stunden-Anzeige auf der Startseite:
/// dieselbe [color] im Ring um den Hauptknopf ([HoursGauge]) und in der
/// Zeile unter dem Stundenkonto ([HoursLegend]).
class HoursPeriod {
  const HoursPeriod(this.label, this.color, this.stats);

  final String label;
  final Color color;
  final PeriodStats stats;

  /// Feiertage und Abwesenheiten zählen wie gearbeitet.
  Duration get done => stats.worked + stats.credited;

  /// Noch zu arbeiten (negativ = Überstunden).
  Duration get remaining => stats.target - done;

  /// Erfüllter Anteil des Solls (0 bis 1; ohne Soll 0).
  double get progress => stats.target <= Duration.zero
      ? 0
      : (done.inSeconds / stats.target.inSeconds).clamp(0.0, 1.0);
}

/// Farben für Tag, Woche und Monat – in beiden Farbschemata gut lesbar und
/// vom Start-/Pause-Knopf (Grün bzw. Rot) unterscheidbar.
List<Color> hoursPeriodColors(Brightness brightness) =>
    brightness == Brightness.dark
        ? const [Color(0xFFFFB74D), Color(0xFF64B5F6), Color(0xFFCE93D8)]
        : const [Color(0xFFEF6C00), Color(0xFF1976D2), Color(0xFF8E24AA)];

/// Blendet [builder] mit [visible] ein und – mit derselben Animation
/// rückwärts – wieder aus. [builder] bekommt den Stand (0 bis 1) und
/// [child].
class _Reveal extends StatefulWidget {
  const _Reveal({
    required this.visible,
    required this.duration,
    required this.builder,
    this.child,
  });

  final bool visible;
  final Duration duration;
  final Widget Function(BuildContext context, Animation<double> t, Widget? child)
      builder;
  final Widget? child;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: widget.visible ? 1 : 0,
  );

  // Ohne eigene Rückwärts-Kurve läuft das Ausblenden exakt spiegelbildlich.
  late final Animation<double> _t =
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);

  @override
  void didUpdateWidget(_Reveal old) {
    super.didUpdateWidget(old);
    if (widget.visible != old.visible) {
      widget.visible ? _controller.forward() : _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _t, widget.child);
}

/// Legt um [child] (den runden Hauptknopf) je [periods]-Eintrag einen
/// Fortschritts-Ring: der erste innen, der letzte außen. Mit [visible]
/// werden die Ringe ein- und (rückwärts) wieder ausgeblendet; ausgeblendet
/// ist das Widget so groß wie [child]. [periods] muss dafür auch während
/// des Ausblendens noch gefüllt sein.
class HoursGauge extends StatelessWidget {
  const HoursGauge({
    super.key,
    required this.periods,
    required this.visible,
    required this.childSize,
    required this.child,
  });

  final List<HoursPeriod> periods;
  final bool visible;
  final double childSize;
  final Widget child;

  static const _stroke = 7.0;
  static const _gap = 5.0;

  @override
  Widget build(BuildContext context) {
    final extra = 2 * periods.length * (_stroke + _gap);
    return _Reveal(
      visible: visible,
      duration: const Duration(milliseconds: 350),
      child: SizedBox.square(dimension: childSize, child: child),
      builder: (context, animation, child) => AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          final t = animation.value;
          return SizedBox.square(
            dimension: childSize + extra * t,
            child: CustomPaint(
              painter: t == 0
                  ? null
                  : _RingsPainter(
                      [for (final p in periods) (p.color, p.progress)],
                      t,
                      childSize / 2,
                    ),
              child: Center(child: child),
            ),
          );
        },
      ),
    );
  }
}

/// Klappt [HoursLegend] mit [visible] auf und – mit derselben Animation
/// rückwärts – wieder zu.
class HoursLegendReveal extends StatelessWidget {
  const HoursLegendReveal({
    super.key,
    required this.periods,
    required this.visible,
  });

  final List<HoursPeriod> periods;
  final bool visible;

  @override
  Widget build(BuildContext context) => _Reveal(
        visible: visible,
        duration: const Duration(milliseconds: 250),
        builder: (context, animation, _) => AnimatedBuilder(
          animation: animation,
          builder: (context, _) => animation.value == 0
              ? const SizedBox(width: double.infinity)
              : ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: animation.value,
                    child: Opacity(
                      opacity: animation.value,
                      child: HoursLegend(periods),
                    ),
                  ),
                ),
        ),
      );
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.rings, this.t, this.innerRadius);

  final List<(Color, double)> rings;

  /// Einblendung (0 bis 1): Die Ringe wachsen mit und füllen sich dabei.
  final double t;
  final double innerRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    // Unter Linux glättet der Renderer (Impeller über OpenGL) im Fenster nur
    // gefüllte Kreise und Rechtecke, Bögen bleiben kantig. In einer eigenen
    // Ebene wird alles geglättet.
    final layer = !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;
    if (layer) canvas.saveLayer(Offset.zero & size, Paint());
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = HoursGauge._stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < rings.length; i++) {
      final (color, progress) = rings[i];
      final radius = innerRadius +
          t *
              (HoursGauge._gap +
                  HoursGauge._stroke / 2 +
                  i * (HoursGauge._stroke + HoursGauge._gap));
      canvas.drawCircle(
          center, radius, paint..color = color.withValues(alpha: 0.2 * t));
      if (progress <= 0) continue;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress * t,
        false,
        paint..color = color.withValues(alpha: t),
      );
    }
    if (layer) canvas.restore();
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      old.t != t ||
      old.innerRadius != innerRadius ||
      old.rings.length != rings.length ||
      [for (var i = 0; i < rings.length; i++) old.rings[i] != rings[i]]
          .contains(true);
}

/// Je Zeitraum eine Zeile: gearbeitet, Gutschrift (Feiertage,
/// Abwesenheiten), Soll und was noch fehlt – in der Farbe des zugehörigen
/// Rings.
class HoursLegend extends StatelessWidget {
  const HoursLegend(this.periods, {super.key});

  final List<HoursPeriod> periods;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        children: [
          const Divider(height: 1),
          for (final p in periods)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 4, right: 12),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: p.color, shape: BoxShape.circle),
                      child: const SizedBox.square(dimension: 12),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.label,
                          style: theme.textTheme.titleSmall
                              ?.copyWith(color: p.color),
                        ),
                        Text(
                          '${formatDuration(p.stats.worked)} h gearbeitet'
                          '${p.stats.credited > Duration.zero ? ' + ${formatDuration(p.stats.credited)} h Gutschrift' : ''}'
                          ' · ${_rest(p)}',
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  if (p.stats.target > Duration.zero)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        '${(p.progress * 100).floor()} %',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: p.color,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _rest(HoursPeriod p) {
    if (p.stats.target <= Duration.zero) return 'kein Soll';
    final soll = 'Soll ${formatDuration(p.stats.target)} h';
    return p.remaining > Duration.zero
        ? 'noch ${formatDuration(p.remaining)} h ($soll)'
        : p.remaining < Duration.zero
            ? '${formatDuration(-p.remaining)} h Überstunden ($soll)'
            : 'Soll erreicht ($soll)';
  }
}
