import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../balance.dart';
import '../click_cursor.dart';
import '../format.dart';

/// Ein Zeitraum (Tag, Woche, Monat) der Stunden-Anzeige auf der Startseite:
/// dieselbe [color] im Ring um den Hauptknopf ([HoursGauge]) und in der
/// Zeile unter dem Stundenkonto ([HoursLegend]).
class HoursPeriod {
  const HoursPeriod(this.label, this.color, this.stats,
      {this.applied = Duration.zero});

  final String label;
  final Color color;
  final PeriodStats stats;

  /// Guthaben des Stundenkontos, das in der Vorschau zusätzlich eingerechnet
  /// wird (0 = nichts anzuwenden).
  final Duration applied;

  /// Feiertage und Abwesenheiten zählen wie gearbeitet.
  Duration get done => stats.worked + stats.credited;

  /// Noch zu arbeiten (negativ = Überstunden).
  Duration get remaining => stats.target - done;

  /// Erfüllter Anteil des Solls (0 bis 1; ohne Soll 0).
  double get progress => stats.target <= Duration.zero
      ? 0
      : (done.inSeconds / stats.target.inSeconds).clamp(0.0, 1.0);

  /// Wie [remaining], in der Vorschau samt [applied].
  Duration remainingWith(bool preview) =>
      preview ? remaining - applied : remaining;

  /// Wie [progress], aber samt [applied] (Vorschau).
  double get previewProgress => stats.target <= Duration.zero
      ? 0
      : ((done + applied).inSeconds / stats.target.inSeconds).clamp(0.0, 1.0);
}

/// Dauer und Kurve, mit der die Vorschau in Ringen und Zeilen ein- und
/// ausgeblendet wird.
const _previewDuration = Duration(milliseconds: 500);
const _previewCurve = Curves.easeInOutCubic;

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
/// des Ausblendens noch gefüllt sein. Mit [preview] wachsen die Ringe um
/// das angewendete Stundenkonto ([HoursPeriod.applied]) – heller als der
/// tatsächliche Stand.
class HoursGauge extends StatelessWidget {
  const HoursGauge({
    super.key,
    required this.periods,
    required this.visible,
    this.preview = false,
    required this.childSize,
    required this.child,
  });

  final List<HoursPeriod> periods;
  final bool visible;
  final bool preview;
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
      builder: (context, animation, child) => TweenAnimationBuilder<double>(
        tween: Tween(end: preview ? 1 : 0),
        duration: _previewDuration,
        curve: _previewCurve,
        child: child,
        builder: (context, applied, child) => AnimatedBuilder(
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
                        [
                          for (final p in periods)
                            (
                              p.color,
                              p.progress,
                              p.progress +
                                  (p.previewProgress - p.progress) * applied,
                            ),
                        ],
                        t,
                        childSize / 2,
                      ),
                child: Center(child: child),
              ),
            );
          },
        ),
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
    this.preview = false,
  });

  final List<HoursPeriod> periods;
  final bool visible;
  final bool preview;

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
                      child: HoursLegend(periods, preview: preview),
                    ),
                  ),
                ),
        ),
      );
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.rings, this.t, this.innerRadius);

  /// Je Ring: Farbe, tatsächlicher Fortschritt und Fortschritt samt
  /// Vorschau (heller gezeichnet, soweit er darüber hinausgeht).
  final List<(Color, double, double)> rings;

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
      final (color, progress, previewed) = rings[i];
      final radius = innerRadius +
          t *
              (HoursGauge._gap +
                  HoursGauge._stroke / 2 +
                  i * (HoursGauge._stroke + HoursGauge._gap));
      canvas.drawCircle(
          center, radius, paint..color = color.withValues(alpha: 0.2 * t));
      final rect = Rect.fromCircle(center: center, radius: radius);
      if (previewed > progress) {
        canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * previewed * t, false,
            paint..color = color.withValues(alpha: 0.45 * t));
      }
      if (progress <= 0) continue;
      canvas.drawArc(
        rect,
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
/// Rings. Mit [preview] ist das angewendete Stundenkonto
/// ([HoursPeriod.applied]) eingerechnet; der Wechsel wird überblendet, die
/// Prozente zählen mit.
class HoursLegend extends StatelessWidget {
  const HoursLegend(this.periods, {super.key, this.preview = false});

  final List<HoursPeriod> periods;
  final bool preview;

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
                        AnimatedSize(
                          duration: _previewDuration,
                          curve: _previewCurve,
                          alignment: Alignment.topLeft,
                          child: AnimatedSwitcher(
                            duration: _previewDuration,
                            switchInCurve: _previewCurve,
                            switchOutCurve: _previewCurve,
                            layoutBuilder: (current, previous) => Stack(
                              alignment: Alignment.topLeft,
                              children: [...previous, ?current],
                            ),
                            child: Text(
                              '${formatDuration(p.stats.worked)} h gearbeitet'
                              '${p.stats.credited > Duration.zero ? ' + ${formatDuration(p.stats.credited)} h Gutschrift' : ''}'
                              '${preview ? ' + ${formatDuration(p.applied)} h Stundenkonto' : ''}'
                              ' · ${_rest(p, preview)}',
                              key: ValueKey(preview),
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (p.stats.target > Duration.zero)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: preview ? 1 : 0),
                        duration: _previewDuration,
                        curve: _previewCurve,
                        builder: (context, applied, _) => Text(
                          '${((p.progress + (p.previewProgress - p.progress) * applied) * 100).floor()} %',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: p.color,
                            fontFeatures: const [
                              FontFeature.tabularFigures()
                            ],
                          ),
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

  static String _rest(HoursPeriod p, bool preview) {
    if (p.stats.target <= Duration.zero) return 'kein Soll';
    final soll = 'Soll ${formatDuration(p.stats.target)} h';
    final remaining = p.remainingWith(preview);
    return remaining > Duration.zero
        ? 'noch ${formatDuration(remaining)} h ($soll)'
        : remaining < Duration.zero
            ? '${formatDuration(-remaining)} h Überstunden ($soll)'
            : 'Soll erreicht ($soll)';
  }
}

/// Der Stand des Stundenkontos als Knopf: Bei Guthaben ruft Antippen
/// [onTap] (Vorschau an/aus; [active] hebt den Knopf hervor und zählt die
/// Zahl auf 0 herunter – das Guthaben ist dann verplant). Ohne Guthaben
/// gibt es nichts anzuwenden – dann wackelt die Zahl nur.
class BalanceButton extends StatefulWidget {
  const BalanceButton({
    super.key,
    required this.balance,
    required this.active,
    required this.onTap,
  });

  final Duration balance;
  final bool active;
  final VoidCallback onTap;

  /// Lässt sich [balance] anwenden? Maßgeblich ist die angezeigte Zahl
  /// (ganze Minuten).
  static bool canApply(Duration balance) => balance.inMinutes > 0;

  @override
  State<BalanceButton> createState() => _BalanceButtonState();
}

class _BalanceButtonState extends State<BalanceButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  void _tap() {
    if (BalanceButton.canApply(widget.balance)) {
      widget.onTap();
    } else {
      HapticFeedback.heavyImpact();
      _shake.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final usable = BalanceButton.canApply(widget.balance);
    final hint = !usable
        ? 'Kein Guthaben zum Anwenden'
        : widget.active
            ? 'Vorschau beenden'
            : 'Als Vorschau auf Tag, Woche und Monat anwenden';
    return AnimatedBuilder(
      animation: _shake,
      // Vier Ausschläge, die auslaufen.
      builder: (context, child) => Transform.translate(
        offset: Offset(
            math.sin(_shake.value * 4 * 2 * math.pi) * 7 * (1 - _shake.value),
            0),
        child: child,
      ),
      child: Tooltip(
        message: hint,
        child: Semantics(
          button: true,
          hint: hint,
          child: Material(
            color: widget.active ? scheme.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              mouseCursor: clickCursor,
              onTap: _tap,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                // Beim Anwenden fließt das Guthaben in die Ringe: Die Zahl
                // zählt auf 0 herunter und beim Beenden wieder hoch.
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: widget.active && usable ? 1 : 0),
                  duration: _previewDuration,
                  curve: _previewCurve,
                  builder: (context, applied, _) => Text(
                    formatSigned(applied == 0
                        ? widget.balance
                        : Duration(
                            seconds: (widget.balance.inSeconds * (1 - applied))
                                .round())),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: widget.active
                          ? scheme.onPrimaryContainer
                          : widget.balance.isNegative
                              ? scheme.error
                              : scheme.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
