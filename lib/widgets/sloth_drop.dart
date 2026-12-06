import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Im Dezember bis einschließlich 2. Weihnachtstag trägt das Faultier
/// Weihnachtsmütze und -pulli.
bool isChristmasSeason(DateTime date) => date.month == 12 && date.day <= 26;

/// Zählt Tipper auf [child]; beim fünften seilt sich ein Faultier vom oberen
/// Bildschirmrand ab und verschwindet unten wieder. Danach zählt es von vorn.
///
/// Unter [child] steht dabei, wie oft noch zu tippen ist – als Hinweis, dass
/// hier etwas passiert. Wer [idleReset] lang nicht weitertippt, fängt von
/// vorn an, und der Hinweis verschwindet.
class SlothTapTrigger extends StatefulWidget {
  const SlothTapTrigger({super.key, required this.child, this.now});

  static const tapsNeeded = 5;

  /// Nach dieser Pause ohne Tipper wird der Zähler zurückgesetzt.
  static const idleReset = Duration(seconds: 3);

  final Widget child;

  /// Für Tests: das heutige Datum.
  final DateTime Function()? now;

  @override
  State<SlothTapTrigger> createState() => _SlothTapTriggerState();
}

class _SlothTapTriggerState extends State<SlothTapTrigger> {
  int _taps = 0;
  bool _running = false;
  Timer? _idle;

  /// Zuletzt angezeigter Hinweis – bleibt stehen, während er ausblendet.
  String _hint = '';

  void _onTap() {
    if (_running) return;
    _idle?.cancel();
    if (++_taps < SlothTapTrigger.tapsNeeded) {
      final left = SlothTapTrigger.tapsNeeded - _taps;
      setState(() => _hint = 'Noch $left-mal tippen …');
      _idle = Timer(SlothTapTrigger.idleReset, () {
        if (mounted) setState(() => _taps = 0);
      });
      return;
    }
    setState(() => _running = true);
    showSlothDrop(
      context,
      christmas: isChristmasSeason((widget.now ?? DateTime.now)()),
      onDone: () {
        _taps = 0;
        _running = false;
      },
    );
  }

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final counting = _taps > 0 && !_running;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          widget.child,
          // Platz bleibt reserviert, damit beim Tippen nichts springt.
          AnimatedOpacity(
            opacity: counting ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: Text(
              _hint,
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: theme.colorScheme.primary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Legt die Faultier-Animation über die ganze App; Eingaben gehen weiter an
/// die App darunter.
void showSlothDrop(BuildContext context,
    {required bool christmas, VoidCallback? onDone}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => Positioned.fill(
      child: IgnorePointer(
        child: SlothDrop(
          christmas: christmas,
          onDone: () {
            entry.remove();
            onDone?.call();
          },
        ),
      ),
    ),
  );
  overlay.insert(entry);
}

/// Das Faultier seilt sich ab, hängt kurz und verschwindet nach unten.
class SlothDrop extends StatefulWidget {
  const SlothDrop({super.key, required this.christmas, this.onDone});

  static const duration = Duration(milliseconds: 7000);

  final bool christmas;
  final VoidCallback? onDone;

  @override
  State<SlothDrop> createState() => _SlothDropState();
}

class _SlothDropState extends State<SlothDrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: SlothDrop.duration)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onDone?.call();
        })
        ..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.infinite,
        painter: SlothPainter(
            progress: _controller, christmas: widget.christmas),
      ),
    );
  }
}

/// Zeichnet das Faultier am Seil. [progress] läuft von 0 bis 1:
/// abseilen (bis 0,35), hängen und blinzeln (bis 0,6), nach unten
/// verschwinden (bis 0,9), zuletzt fällt das Seil hinterher.
class SlothPainter extends CustomPainter {
  SlothPainter({required this.progress, required this.christmas})
      : super(repaint: progress);

  final Animation<double> progress;
  final bool christmas;

  /// Höhe des Faultiers von den Händen bis zu den Füßen (unskaliert).
  static const _height = 215.0;

  static const _fur = Color(0xFF9C7B5E);
  static const _furDark = Color(0xFF86674D);
  static const _belly = Color(0xFFB89A7E);
  static const _face = Color(0xFFF0E2C8);
  static const _patch = Color(0xFF5B4032);
  static const _nose = Color(0xFF3E2A20);
  static const _rope = Color(0xFFA08C6C);
  static const _red = Color(0xFFC62828);
  static const _green = Color(0xFF2E7D32);
  static const _white = Color(0xFFFAFAFA);

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final s = (size.shortestSide / 360).clamp(0.8, 1.4);
    final cx = size.width / 2;

    final startY = -_height * s - 10;
    final stopY = size.height * 0.28;
    final endY = size.height + 30 * s;
    double y;
    var ropeTop = 0.0;
    if (t < 0.35) {
      y = _lerp(startY, stopY, Curves.easeOutCubic.transform(t / 0.35));
    } else if (t < 0.6) {
      y = stopY;
    } else if (t < 0.9) {
      y = _lerp(stopY, endY, Curves.easeInCubic.transform((t - 0.6) / 0.3));
    } else {
      y = endY;
      ropeTop =
          _lerp(0, size.height, Curves.easeIn.transform((t - 0.9) / 0.1));
    }

    // Leichtes Pendeln am Seil.
    final dx = math.sin(t * 2 * math.pi * 4) * 7 * s;
    final hands = Offset(cx + dx, y);
    canvas.drawLine(
        Offset(cx, ropeTop),
        hands,
        Paint()
          ..color = _rope
          ..strokeWidth = 3 * s
          ..strokeCap = StrokeCap.round);
    if (y <= -_height * s || y >= size.height) return;

    final blink = (t > 0.43 && t < 0.455) || (t > 0.52 && t < 0.545);
    canvas.save();
    canvas.translate(hands.dx, hands.dy);
    canvas.rotate(-math.atan2(dx, math.max(y - ropeTop, 60 * s)) * 3);
    canvas.scale(s);
    _paintSloth(canvas, blink: blink);
    canvas.restore();
  }

  void _paintSloth(Canvas canvas, {required bool blink}) {
    final fill = Paint()..isAntiAlias = true;
    Paint limb(Color color, [double width = 17]) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    final claw = Paint()
      ..color = _face
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    const body = Rect.fromLTRB(-34, 88, 34, 178);

    for (final side in const [-1.0, 1.0]) {
      // Bein mit Krallen.
      final leg = Path()
        ..moveTo(side * 20, 166)
        ..quadraticBezierTo(side * 40, 180, side * 32, 204);
      canvas.drawPath(leg, limb(_furDark));
      for (final c in const [-5.0, 0.0, 5.0]) {
        canvas.drawLine(Offset(side * 32 + c, 208),
            Offset(side * 32 + c * 1.3, 215), claw);
      }

      // Arm von der Schulter hoch zum Seil.
      final arm = Path()
        ..moveTo(side * 26, 98)
        ..quadraticBezierTo(side * 48, 44, side * 5, 4);
      canvas.drawPath(arm, limb(_furDark));
      if (christmas) {
        final metric = arm.computeMetrics().first;
        final sleeve = metric.length * 0.6;
        canvas.drawPath(metric.extractPath(0, sleeve), limb(_red, 19));
        canvas.drawPath(
            metric.extractPath(sleeve - 5, sleeve), limb(_white, 20));
      }
      for (final c in const [-4.0, 0.0, 4.0]) {
        canvas.drawLine(Offset(side * 5 + c, 0),
            Offset(side * 5 + c - side * 5, -7), claw);
      }
    }

    // Rumpf.
    canvas.drawOval(body, fill..color = _fur);
    if (christmas) {
      _paintSweater(canvas, body);
    } else {
      canvas.drawOval(
          const Rect.fromLTRB(-22, 104, 22, 170), fill..color = _belly);
    }

    // Kopf und Gesicht.
    canvas.drawCircle(const Offset(0, 72), 28, fill..color = _fur);
    canvas.drawOval(
        Rect.fromCenter(center: const Offset(0, 76), width: 46, height: 38),
        fill..color = _face);
    for (final side in const [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(side * 13, 75);
      canvas.rotate(side * 0.5);
      canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 18, height: 10),
          fill..color = _patch);
      canvas.restore();
      final eye = Offset(side * 11, 74);
      if (blink) {
        canvas.drawLine(eye.translate(-3, 0), eye.translate(3, 0),
            claw..color = _face);
      } else {
        canvas.drawCircle(eye, 3, fill..color = Colors.black);
        canvas.drawCircle(eye.translate(1, -1), 1, fill..color = _white);
      }
    }
    canvas.drawOval(
        Rect.fromCenter(center: const Offset(0, 82), width: 10, height: 6),
        fill..color = _nose);
    canvas.drawArc(
        Rect.fromCenter(center: const Offset(0, 84), width: 18, height: 12),
        0.2 * math.pi,
        0.6 * math.pi,
        false,
        Paint()
          ..color = _nose
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round);

    if (christmas) _paintHat(canvas);
  }

  void _paintSweater(Canvas canvas, Rect body) {
    final fill = Paint();
    canvas.save();
    canvas.clipPath(Path()..addOval(body));
    canvas.drawRect(body, fill..color = _red);
    // Grüner Streifen mit weißen Punkten.
    canvas.drawRect(
        const Rect.fromLTRB(-40, 138, 40, 152), fill..color = _green);
    for (var x = -30.0; x <= 30; x += 10) {
      canvas.drawCircle(Offset(x, 145), 2, fill..color = _white);
    }
    // Zickzack darüber und darunter.
    final zigzag = Paint()
      ..color = _white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round;
    for (final base in const [126.0, 164.0]) {
      final path = Path()..moveTo(-40, base);
      var up = true;
      for (var x = -32.0; x <= 40; x += 8) {
        path.lineTo(x, base + (up ? -7 : 0));
        up = !up;
      }
      canvas.drawPath(path, zigzag);
    }
    // Bündchen am Saum.
    canvas.drawRect(
        const Rect.fromLTRB(-40, 171, 40, 180), fill..color = _white);
    canvas.restore();
  }

  void _paintHat(Canvas canvas) {
    final fill = Paint();
    final hat = Path()
      ..moveTo(-27, 56)
      ..quadraticBezierTo(-22, 20, 8, 22)
      ..quadraticBezierTo(36, 22, 41, 46)
      ..quadraticBezierTo(31, 36, 26, 56)
      ..close();
    canvas.drawPath(hat, fill..color = _red);
    canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTRB(-31, 50, 31, 62),
            const Radius.circular(6)),
        fill..color = _white);
    canvas.drawCircle(const Offset(41, 49), 7, fill..color = _white);
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  @override
  bool shouldRepaint(SlothPainter oldDelegate) =>
      oldDelegate.christmas != christmas || oldDelegate.progress != progress;
}
