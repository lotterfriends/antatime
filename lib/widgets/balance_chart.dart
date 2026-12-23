import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../format.dart';
import '../year_report.dart';

/// Verlauf des Stundenkontos über das Jahr als Linie mit Nulllinie. Beim
/// Tippen, waagerechten Wischen oder Überfahren mit der Maus nennt die Zeile
/// darüber Datum und Stand des Tages.
class BalanceChart extends StatefulWidget {
  const BalanceChart({super.key, required this.report});

  final YearReport report;

  @override
  State<BalanceChart> createState() => _BalanceChartState();
}

class _BalanceChartState extends State<BalanceChart> {
  /// Ausgewählter Tag (Platz in [YearReport.balances]).
  int? _selected;

  @override
  void didUpdateWidget(BalanceChart old) {
    super.didUpdateWidget(old);
    final s = _selected;
    if (old.report.year != widget.report.year ||
        (s != null && s >= widget.report.balances.length)) {
      _selected = null;
    }
  }

  void _select(double dx, _Geometry g) {
    final i = g.indexAt(dx);
    if (i != _selected) setState(() => _selected = i);
  }

  void _clear() {
    if (_selected != null) setState(() => _selected = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final r = widget.report;
    final i = _selected ?? r.balances.length - 1;
    final value = r.balances[i];
    final labelStyle =
        theme.textTheme.labelSmall!.copyWith(color: c.onSurfaceVariant);
    final scaler = MediaQuery.textScalerOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            Text('${formatSigned(value)} h',
                style: theme.textTheme.headlineSmall),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('am ${formatDateShort(r.dayAt(i))}',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: c.onSurfaceVariant)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, box) {
          final g = _Geometry(r, Size(box.maxWidth, 200), labelStyle, scaler);
          return Semantics(
            label: 'Verlauf des Stundenkontos ${r.year}: '
                'zu Beginn ${formatSigned(r.openingBalance)} Stunden, '
                'zuletzt ${formatSigned(r.closingBalance)} Stunden',
            child: MouseRegion(
              onHover: (e) => _select(e.localPosition.dx, g),
              onExit: (_) => _clear(),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _select(d.localPosition.dx, g),
                onHorizontalDragUpdate: (d) => _select(d.localPosition.dx, g),
                child: CustomPaint(
                  size: g.size,
                  painter: _BalancePainter(
                    geometry: g,
                    selected: _selected,
                    line: c.primary,
                    grid: c.outlineVariant,
                    zero: c.outline,
                    surface: c.surface,
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}

/// Maße und Skalen des Diagramms.
class _Geometry {
  _Geometry(this.report, this.size, this.labelStyle, this.scaler) {
    var lo = report.openingBalance, hi = report.openingBalance;
    for (final b in report.balances) {
      if (b < lo) lo = b;
      if (b > hi) hi = b;
    }
    // Die Null gehört immer dazu.
    final low = math.min(0.0, lo.inMinutes / 60);
    final high = math.max(0.0, hi.inMinutes / 60);
    step = _niceStep(high - low);
    bottomTick = (low / step).floor();
    topTick = math.max((high / step).ceil(), bottomTick + 1);
    var width = 0.0;
    for (var t = bottomTick; t <= topTick; t++) {
      width = math.max(width, label(tickLabel(t)).width);
    }
    final textHeight = label('J').height;
    plot = Rect.fromLTRB(width + 8, textHeight / 2, size.width - 6,
        size.height - textHeight - 6);
    _offset = _daysBetween(DateTime(report.year), report.firstDay);
    _days = _daysBetween(DateTime(report.year), DateTime(report.year + 1));
  }

  final YearReport report;
  final Size size;
  final TextStyle labelStyle;
  final TextScaler scaler;

  /// Abstand der Hilfslinien in Stunden; unterste und oberste Linie als
  /// Vielfaches davon.
  late final int step, bottomTick, topTick;
  late final Rect plot;
  late final int _offset, _days;

  static int _daysBetween(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day)
          .difference(DateTime.utc(a.year, a.month, a.day))
          .inDays;

  /// 1, 2, 5, 10, 20, 50 … – höchstens etwa vier Abschnitte.
  static int _niceStep(double range) {
    for (var base = 1;; base *= 10) {
      for (final f in const [1, 2, 5]) {
        if (range <= base * f * 4) return base * f;
      }
    }
  }

  String tickLabel(int tick) {
    final h = tick * step;
    return '${h > 0 ? '+' : h < 0 ? '−' : ''}${h.abs()} h';
  }

  TextPainter label(String text) => TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();

  double y(double hours) =>
      plot.bottom -
      plot.height * (hours - bottomTick * step) / ((topTick - bottomTick) * step);

  double xOfDay(int day) => plot.left + plot.width * day / _days;

  double xOfMonth(int month) =>
      xOfDay(_daysBetween(DateTime(report.year), DateTime(report.year, month)));

  /// Stand am Ende des Tages [i]; −1 = Stand vor dem ersten Tag.
  Offset point(int i) {
    final b = i < 0 ? report.openingBalance : report.balances[i];
    return Offset(xOfDay(_offset + i + 1), y(b.inMinutes / 60));
  }

  int indexAt(double dx) =>
      ((dx - plot.left) / plot.width * _days - _offset - 1)
          .round()
          .clamp(0, report.balances.length - 1);
}

class _BalancePainter extends CustomPainter {
  _BalancePainter({
    required this.geometry,
    required this.selected,
    required this.line,
    required this.grid,
    required this.zero,
    required this.surface,
  });

  final _Geometry geometry;
  final int? selected;
  final Color line, grid, zero, surface;

  @override
  void paint(Canvas canvas, Size size) {
    final g = geometry;
    final plot = g.plot;

    for (var t = g.bottomTick; t <= g.topTick; t++) {
      final y = g.y((t * g.step).toDouble());
      canvas.drawLine(
          Offset(plot.left, y),
          Offset(plot.right, y),
          Paint()
            ..color = t == 0 ? zero : grid
            ..strokeWidth = 1);
      final text = g.label(g.tickLabel(t));
      text.paint(
          canvas, Offset(plot.left - 8 - text.width, y - text.height / 2));
    }
    for (var m = 1; m <= 12; m++) {
      final text = g.label('JFMAMJJASOND'[m - 1]);
      final center = (g.xOfMonth(m) + g.xOfMonth(m + 1)) / 2;
      text.paint(canvas, Offset(center - text.width / 2, plot.bottom + 6));
    }

    final last = g.report.balances.length - 1;
    final first = g.point(-1);
    final path = Path()..moveTo(first.dx, first.dy);
    for (var i = 0; i <= last; i++) {
      final p = g.point(i);
      path.lineTo(p.dx, p.dy);
    }
    final end = g.point(last);
    canvas.drawPath(
        Path.from(path)
          ..lineTo(end.dx, g.y(0))
          ..lineTo(first.dx, g.y(0))
          ..close(),
        Paint()..color = line.withValues(alpha: 0.12));
    canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round);

    final p = g.point(selected ?? last);
    if (selected != null) {
      canvas.drawLine(
          Offset(p.dx, plot.top),
          Offset(p.dx, plot.bottom),
          Paint()
            ..color = zero
            ..strokeWidth = 1);
    }
    canvas.drawCircle(p, 6, Paint()..color = surface);
    canvas.drawCircle(p, 4, Paint()..color = line);
  }

  @override
  bool shouldRepaint(_BalancePainter old) =>
      old.geometry.report != geometry.report ||
      old.geometry.size != geometry.size ||
      old.geometry.labelStyle != geometry.labelStyle ||
      old.geometry.scaler != geometry.scaler ||
      old.selected != selected ||
      old.line != line ||
      old.surface != surface;
}
