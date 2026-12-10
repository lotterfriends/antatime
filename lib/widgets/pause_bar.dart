import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../break_insert.dart';
import '../models.dart';

/// Raster, auf das eine gezogene Pause einrastet.
const pauseBarSnap = Duration(minutes: 5);

/// Was beim Ziehen im [PauseBar] bewegt wird.
enum PauseDrag { move, start, end }

/// Auf volle Stunden gerundeter Bereich der Arbeitszeiten am [day] (eine
/// laufende reicht bis [now]). `null`, wenn es an dem Tag keine gibt.
(DateTime, DateTime)? pauseBarRange(
    List<WorkSession> sessions, DateTime day, DateTime now) {
  final d = dayOf(day);
  final dayEnd = DateTime(d.year, d.month, d.day + 1);
  DateTime? first, last;
  for (final s in sessionsOn(sessions, d, now)) {
    final start = s.start.isBefore(d) ? d : s.start;
    final e = s.end ?? now;
    final end = e.isAfter(dayEnd) ? dayEnd : e;
    if (first == null || start.isBefore(first)) first = start;
    if (last == null || end.isAfter(last)) last = end;
  }
  if (first == null || last == null) return null;
  final from = DateTime(first.year, first.month, first.day, first.hour);
  var to = DateTime(last.year, last.month, last.day, last.hour);
  if (to.isBefore(last)) to = to.add(const Duration(hours: 1));
  if (!to.isAfter(from)) to = from.add(const Duration(hours: 1));
  return (from, to);
}

DateTime _snap(DateTime t) {
  final day = DateTime(t.year, t.month, t.day);
  final steps =
      (t.difference(day).inSeconds / pauseBarSnap.inSeconds).round();
  return day.add(pauseBarSnap * steps);
}

DateTime _clamp(DateTime t, DateTime lo, DateTime hi) =>
    t.isBefore(lo) ? lo : (t.isAfter(hi) ? hi : t);

/// Die Pause [start], um [delta] gezogen: als Ganzes verschoben
/// ([PauseDrag.move], die Länge bleibt) oder an Beginn bzw. Ende gezogen.
/// Das Ergebnis rastet auf [pauseBarSnap] ein, bleibt in [limits] und
/// mindestens [pauseBarSnap] lang. Ohne spürbare Bewegung bleibt [start],
/// wie sie ist (auch abseits des Rasters).
(DateTime, DateTime) dragPause(PauseDrag mode, (DateTime, DateTime) start,
    Duration delta, (DateTime, DateTime) limits) {
  if (delta.abs() < pauseBarSnap ~/ 2) return start;
  final (from, to) = start;
  final (lo, hi) = limits;
  switch (mode) {
    case PauseDrag.move:
      final length = to.difference(from);
      final latest = hi.subtract(length);
      if (latest.isBefore(lo)) return start;
      final f = _clamp(_snap(from.add(delta)), lo, latest);
      return (f, f.add(length));
    case PauseDrag.start:
      final latest = to.subtract(pauseBarSnap);
      if (latest.isBefore(lo)) return start;
      return (_clamp(_snap(from.add(delta)), lo, latest), to);
    case PauseDrag.end:
      final earliest = from.add(pauseBarSnap);
      if (earliest.isAfter(hi)) return start;
      return (from, _clamp(_snap(to.add(delta)), earliest, hi));
  }
}

/// Zeitstrahl eines Tages mit der Pause als Block zum Anfassen: in der
/// Mitte gezogen wandert sie, an den Rändern wird sie länger oder kürzer.
/// Ein Tipp daneben setzt sie dorthin. Die Uhrzeit-Felder des Blatts
/// bleiben der genaue (und per Tastatur bedienbare) Weg.
class PauseBar extends StatefulWidget {
  const PauseBar({
    super.key,
    required this.sessions,
    required this.day,
    required this.now,
    required this.pause,
    required this.onChanged,
    this.bounds,
  });

  /// Arbeitszeiten, wie sie jetzt sind (ohne die neue Pause).
  final List<WorkSession> sessions;
  final DateTime day;
  final DateTime now;

  /// Die Pause, wie eingegeben – `null`, solange Beginn oder Ende fehlt.
  final (DateTime, DateTime)? pause;

  /// Engerer Bereich, in dem die Pause liegen darf – beim Ändern einer
  /// bestehenden Pause der Raum zwischen ihren Nachbarn. Ohne Angabe der
  /// ganze Balken (bis jetzt).
  final (DateTime, DateTime)? bounds;
  final void Function(DateTime from, DateTime to) onChanged;

  @override
  State<PauseBar> createState() => _PauseBarState();
}

class _PauseBarState extends State<PauseBar> {
  PauseDrag? _mode;
  double _dragX = 0;
  (DateTime, DateTime)? _dragStart;

  static const _barH = 10.0;
  static const _blockH = 32.0;
  static const _labelH = 14.0;

  @override
  Widget build(BuildContext context) {
    final range = pauseBarRange(widget.sessions, widget.day, widget.now);
    if (range == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final (from, to) = range;
    final spanUs = to.difference(from).inMicroseconds;
    // Eine Pause in der Zukunft gibt es nicht.
    final nowMinute = DateTime(widget.now.year, widget.now.month,
        widget.now.day, widget.now.hour, widget.now.minute);
    var limits = (from, nowMinute.isBefore(to) ? nowMinute : to);
    final bounds = widget.bounds;
    if (bounds != null) {
      limits = (
        bounds.$1.isAfter(limits.$1) ? bounds.$1 : limits.$1,
        bounds.$2.isBefore(limits.$2) ? bounds.$2 : limits.$2
      );
    }
    final hours = to.difference(from).inHours;
    final step = hours <= 10 ? 1 : (hours <= 20 ? 2 : 3);
    final labelStyle = theme.textTheme.labelSmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final pause = widget.pause;
    final d = dayOf(widget.day);
    final dayEnd = DateTime(d.year, d.month, d.day + 1);

    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      double x(DateTime t) => (w * t.difference(from).inMicroseconds / spanUs)
          .clamp(0.0, w)
          .toDouble();
      Duration span(double dx) =>
          Duration(microseconds: (spanUs * dx / w).round());

      final left = pause == null ? null : x(pause.$1);
      final right = pause == null ? null : x(pause.$2);
      final shown = left != null && right != null && right > left;

      /// Die Pause mit ihrer Mitte nach [px] setzen (neu: 30 Minuten).
      void placeAt(double px) {
        final length = shown
            ? pause!.$2.difference(pause.$1)
            : defaultBreakLength;
        final latest = limits.$2.subtract(length);
        if (latest.isBefore(limits.$1)) return;
        final f = _clamp(_snap(from.add(span(px)).subtract(length ~/ 2)),
            limits.$1, latest);
        widget.onChanged(f, f.add(length));
      }

      PauseDrag? hit(double px) {
        if (!shown) return null;
        final grip = min(14.0, (right - left) / 3);
        if (px >= left - 10 && px <= left + grip) return PauseDrag.start;
        if (px >= right - grip && px <= right + 10) return PauseDrag.end;
        if (px > left && px < right) return PauseDrag.move;
        return null;
      }

      return Semantics(
        label: 'Zeitstrahl des Tages. Die Pause lässt sich ziehen; genaue '
            'Zeiten über die Felder Von und Bis.',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Entscheidend ist, wo der Finger aufsetzt – nicht, wo die
          // Bewegung als Ziehen erkannt wird (das wäre schon am Griff vorbei).
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: (e) {
            if (hit(e.localPosition.dx) == null) placeAt(e.localPosition.dx);
          },
          onHorizontalDragStart: (e) {
            var mode = hit(e.localPosition.dx);
            if (mode == null) {
              // Daneben angesetzt: Die Pause springt unter den Finger.
              placeAt(e.localPosition.dx);
              mode = PauseDrag.move;
            }
            _mode = mode;
            _dragX = 0;
            _dragStart = null;
          },
          onHorizontalDragUpdate: (e) {
            final mode = _mode;
            // Nach einem Sprung erst von der neuen Lage aus ziehen.
            _dragStart ??= widget.pause;
            final start = _dragStart;
            if (mode == null || start == null) return;
            _dragX += e.delta.dx;
            final next = dragPause(mode, start, span(_dragX), limits);
            if (next != widget.pause) widget.onChanged(next.$1, next.$2);
          },
          onHorizontalDragEnd: (_) => _mode = null,
          onHorizontalDragCancel: () => _mode = null,
          child: SizedBox(
            height: _blockH + 4 + _labelH,
            width: w,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: (_blockH - _barH) / 2,
                  height: _barH,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(_barH / 2),
                    ),
                  ),
                ),
                for (final s in sessionsOn(widget.sessions, d, widget.now))
                  Positioned(
                    left: x(s.start.isBefore(d) ? d : s.start),
                    width: max(
                        2.0,
                        x((s.end ?? widget.now).isAfter(dayEnd)
                                ? dayEnd
                                : (s.end ?? widget.now)) -
                            x(s.start.isBefore(d) ? d : s.start)),
                    top: (_blockH - _barH) / 2,
                    height: _barH,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(_barH / 2),
                      ),
                    ),
                  ),
                if (shown)
                  Positioned(
                    left: left,
                    width: max(6.0, right - left),
                    top: 0,
                    height: _blockH,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerLow,
                          border: Border.all(
                              color: theme.colorScheme.tertiary, width: 2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: right - left >= 30
                            ? Icon(Icons.coffee_outlined,
                                size: 16, color: theme.colorScheme.tertiary)
                            : null,
                      ),
                    ),
                  ),
                for (var h = 0; h <= hours; h += step)
                  Positioned(
                    left: h == 0
                        ? 0
                        : (x(from.add(Duration(hours: h))) - 20)
                            .clamp(0.0, w - 40),
                    top: _blockH + 4,
                    width: 40,
                    child: Text(
                      '${from.add(Duration(hours: h)).hour}',
                      textAlign: h == 0
                          ? TextAlign.left
                          : (h + step > hours && h == hours
                              ? TextAlign.right
                              : TextAlign.center),
                      style: labelStyle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    });
  }
}
