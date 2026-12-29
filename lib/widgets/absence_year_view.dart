import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../balance.dart';
import '../click_cursor.dart';
import '../format.dart';
import '../models.dart';
import '../screens/absences_screen.dart';

/// Hintergrundfarbe eines Tages je Abwesenheitsart.
Color absenceColor(ColorScheme c, AbsenceType t) => switch (t) {
  AbsenceType.vacation => c.tertiaryContainer,
  AbsenceType.sick => c.errorContainer,
  AbsenceType.other => c.secondaryContainer,
  AbsenceType.holiday => c.primaryContainer,
  // Überstundenabbau: eigenes Violett, damit er sich von Urlaub und anderen
  // Abwesenheiten (aus dem Farbschema) abhebt.
  AbsenceType.overtime => c.brightness == Brightness.dark
      ? const Color(0xFF5B3F8C)
      : const Color(0xFFE3D4F7),
  // Ferien/Schließzeit: eigene Farbe außerhalb des Farbschemas, damit sie
  // sich von allen Abwesenheiten abhebt (im Kalender als Tönung mit
  // Streifen am unteren Rand, siehe [_MonthGrid]).
  AbsenceType.closure => c.brightness == Brightness.dark
      ? const Color(0xFFFFCA28)
      : const Color(0xFFFF8F00),
};

Color _absenceOnColor(ColorScheme c, AbsenceType t) => switch (t) {
  AbsenceType.vacation => c.onTertiaryContainer,
  AbsenceType.sick => c.onErrorContainer,
  AbsenceType.other => c.onSecondaryContainer,
  AbsenceType.holiday => c.onPrimaryContainer,
  AbsenceType.overtime => c.brightness == Brightness.dark
      ? const Color(0xFFF1E7FF)
      : const Color(0xFF3A1E66),
  AbsenceType.closure => c.onSurface,
};

/// Jahreskalender mit allen Monaten und eingetragenen Abwesenheiten.
///
/// Ein Klick auf einen Tag trägt eine Abwesenheit ein (bzw. öffnet die
/// vorhandene), mit gedrückter Maustaste – auf Touch-Geräten nach langem
/// Drücken – lässt sich ein Zeitraum markieren, auch über Monate hinweg.
///
/// Feiertage zeigen ihren Namen als Tooltip: mit der Maus beim Darüberfahren,
/// auf Touch-Geräten beim Antippen (eingetragen wird dort nach langem
/// Drücken). Unter jedem Monat steht, was darin markiert ist.
class AbsenceYearView extends StatefulWidget {
  const AbsenceYearView({super.key});

  @override
  State<AbsenceYearView> createState() => _AbsenceYearViewState();
}

class _AbsenceYearViewState extends State<AbsenceYearView> {
  late int _year;
  DateTime? _anchor;
  DateTime? _current;

  /// Monatskarte des aktuellen Monats (zum Hinscrollen beim Öffnen).
  final _currentMonthKey = GlobalKey();

  final _scroll = ScrollController();

  /// Tooltips der Feiertage, um sie beim Antippen zu zeigen.
  final _holidayTips = <DateTime, GlobalKey<TooltipState>>{};

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Anderes Jahr anzeigen, beginnend beim Januar.
  void _shiftYear(int delta) {
    setState(() => _year += delta);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  static const _touchDevices = {
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
  };

  @override
  void initState() {
    super.initState();
    _year = DateTime.now().year;
    // Beim Öffnen zum aktuellen Monat scrollen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _currentMonthKey.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx);
    });
  }

  bool get _selecting => _anchor != null;

  DateTime? get _selFrom =>
      _selecting ? (_anchor!.isBefore(_current!) ? _anchor : _current) : null;

  DateTime? get _selTo =>
      _selecting ? (_anchor!.isBefore(_current!) ? _current : _anchor) : null;

  /// Der Tag unter [global], falls dort ein Tag des Kalenders liegt.
  DateTime? _dayAt(Offset global) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      global,
      View.of(context).viewId,
    );
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderMetaData && target.metaData is _DayTag) {
        return (target.metaData as _DayTag).day;
      }
    }
    return null;
  }

  void _start(Offset global) {
    final d = _dayAt(global);
    if (d == null) return;
    setState(() => _anchor = _current = d);
  }

  void _update(Offset global) {
    if (!_selecting) return;
    final d = _dayAt(global);
    if (d != null && d != _current) setState(() => _current = d);
  }

  void _cancel() {
    if (_selecting) setState(() => _anchor = _current = null);
  }

  Future<void> _finish() async {
    if (!_selecting) return;
    await _open(_selFrom!, _selTo!);
    if (mounted) _cancel();
  }

  /// Tippen auf Touch-Geräten: Ein Feiertag zeigt seinen Namen, jeder andere
  /// Tag öffnet sich. Ein halber Feiertag mit eigener Abwesenheit öffnet
  /// diese.
  void _tap(Offset global) {
    final d = _dayAt(global);
    if (d == null) return;
    final calc = context.read<AppState>().calc;
    final holiday =
        calc.holidayFor(d) != null ||
        (calc.halfHolidayFor(d) != null && calc.absenceFor(d) == null);
    if (holiday) {
      _holidayTips[d]?.currentState?.ensureTooltipVisible();
      return;
    }
    _start(global);
    _finish();
  }

  /// Öffnet die Abwesenheit am Tag bzw. das Eintragen für [from]–[to].
  Future<void> _open(DateTime from, DateTime to) async {
    final state = context.read<AppState>();
    Absence? existing;
    if (from == to) {
      for (final a in state.data.absences) {
        if (a.covers(from)) {
          existing = a;
          break;
        }
      }
    }
    if (existing != null) {
      await showAbsenceEditor(context, absence: existing);
    } else {
      await showAbsenceEditor(
        context,
        range: DateTimeRange(start: from, end: to),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final calc = state.calc;
    final theme = Theme.of(context);
    final today = dayOf(state.now);

    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Vorheriges Jahr',
              onPressed: () => _shiftYear(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                '$_year',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Nächstes Jahr',
              onPressed: () => _shiftYear(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        _Summary(year: _year, calc: calc),
        const Divider(),
        Expanded(
          child: Listener(
            // Maus: Klicken bzw. Ziehen markiert sofort.
            onPointerDown: (e) {
              if (e.kind == PointerDeviceKind.mouse &&
                  e.buttons == kPrimaryMouseButton) {
                _start(e.position);
              }
            },
            onPointerMove: (e) {
              if (e.kind == PointerDeviceKind.mouse) _update(e.position);
            },
            onPointerUp: (e) {
              if (e.kind == PointerDeviceKind.mouse) _finish();
            },
            onPointerCancel: (e) {
              if (e.kind == PointerDeviceKind.mouse) _cancel();
            },
            // Touch: Tippen = ein Tag (Feiertag: Name), lange drücken und ziehen = Zeitraum
            // (normales Wischen scrollt weiterhin).
            child: GestureDetector(
              supportedDevices: _touchDevices,
              onTapUp: (d) => _tap(d.globalPosition),
              onLongPressStart: (d) => _start(d.globalPosition),
              onLongPressMoveUpdate: (d) => _update(d.globalPosition),
              onLongPressEnd: (_) => _finish(),
              onLongPressCancel: _cancel,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const pad = 12.0;
                  const gap = 12.0;
                  final width = constraints.maxWidth - 2 * pad;
                  final cols = (width / 250).floor().clamp(1, 4);
                  final monthWidth = (width - gap * (cols - 1)) / cols;
                  final notes = [
                    for (var m = 1; m <= 12; m++)
                      _monthNotes(calc, DateTime(_year, m)),
                  ];
                  // Monate nebeneinander gleich hoch: Platz wie der Monat mit
                  // den meisten Wochen bzw. Zeilen in der Reihe.
                  int rowMax(int m, int Function(int month) value) {
                    final first = (m - 1) ~/ cols * cols + 1;
                    return [
                      for (var i = first; i < first + cols && i <= 12; i++)
                        value(i),
                    ].reduce(math.max);
                  }

                  return SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(pad, 0, pad, 88),
                    child: Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (var m = 1; m <= 12; m++)
                          SizedBox(
                            key: _year == today.year && m == today.month
                                ? _currentMonthKey
                                : null,
                            width: monthWidth,
                            child: _MonthGrid(
                              month: DateTime(_year, m),
                              calc: calc,
                              today: today,
                              selFrom: _selFrom,
                              selTo: _selTo,
                              onOpen: (d) => _open(d, d),
                              notes: notes[m - 1],
                              noteLines: rowMax(m, (i) => notes[i - 1].length),
                              weeks: rowMax(
                                m,
                                (i) => _weeksIn(DateTime(_year, i)),
                              ),
                              tipKey: (d) => _holidayTips.putIfAbsent(
                                d,
                                GlobalKey<TooltipState>.new,
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Runde Tagesform: Kreis in der Mitte, optional mit Band zum linken
/// und/oder rechten Nachbartag.
class _DayShape extends StatelessWidget {
  const _DayShape({
    this.color,
    this.border,
    this.left = false,
    this.right = false,
    this.circle = true,
    this.half = false,
  });

  final Color? color;
  final BoxBorder? border;
  final bool left;
  final bool right;
  final bool circle;

  /// Nur die rechte Hälfte des Kreises (halber Feiertag = Nachmittag frei).
  final bool half;

  static const _inset = 1.5;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (left || right)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: _inset),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: left ? ColoredBox(color: color!) : const SizedBox(),
              ),
              Expanded(
                child: right ? ColoredBox(color: color!) : const SizedBox(),
              ),
            ],
          ),
        ),
      if (circle)
        Center(
          child: AspectRatio(
            aspectRatio: 1,
            child: Padding(
              padding: const EdgeInsets.all(_inset),
              child: ClipRect(
                clipper: half ? const _RightHalf() : null,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    border: border,
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _RightHalf extends CustomClipper<Rect> {
  const _RightHalf();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(size.width / 2, 0, size.width, size.height);

  @override
  bool shouldReclip(_RightHalf oldClipper) => false;
}

/// Markiert ein Tagesfeld für die Treffer-Ermittlung beim Ziehen.
class _DayTag {
  const _DayTag(this.day);
  final DateTime day;
}

/// Verbrauchte Arbeitstage je Abwesenheitsart im Jahr und Legende.
class _Summary extends StatelessWidget {
  const _Summary({required this.year, required this.calc});

  final int year;
  final BalanceCalculator calc;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final days = _typeDays(calc, year);
    // Feiertage immer zeigen (auch Heiligabend und Silvester als halbe).
    final types = [
      for (final t in AbsenceType.editable)
        // Überstundenabbau nur zeigen, wenn es welchen gibt.
        if (t != AbsenceType.overtime || days[t]!.isNotEmpty) t,
      AbsenceType.holiday,
      // Nur zeigen, wenn es welche gibt.
      if (days[AbsenceType.closure]!.isNotEmpty) AbsenceType.closure,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 4,
        runSpacing: 0,
        alignment: WrapAlignment.center,
        children: [
          for (final t in types)
            InkWell(
              mouseCursor: clickCursor,
              borderRadius: BorderRadius.circular(8),
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => _TypeDaysDialog(
                  type: t,
                  year: year,
                  days: days[t]!,
                  // Tage, die einen Zeitraum nicht unterbrechen: freie
                  // Tage und ganze Feiertage.
                  isGap: (d) =>
                      !calc.settingsFor(d).workdays.contains(d.weekday) ||
                      calc.holidayFor(d) != null,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: absenceColor(c, t),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${_shortLabel(t)}: '
                      '${formatHoursNumber(_sum(days[t]!))}',
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _shortLabel(AbsenceType t) => switch (t) {
  AbsenceType.other => 'Andere',
  AbsenceType.closure => 'Ferien',
  _ => t.label,
};

/// Ein Arbeitstag mit Abwesenheit einer Art.
class _TypeDay {
  const _TypeDay(this.day, {this.half = false, this.name});

  final DateTime day;

  /// Zählt nur halb (halber Feiertag).
  final bool half;

  /// Name des Feiertags.
  final String? name;
}

double _sum(List<_TypeDay> days) =>
    days.fold(0.0, (n, d) => n + (d.half ? 0.5 : 1));

/// Arbeitstage des Jahres je Abwesenheitsart (wie in der Legende gezählt).
Map<AbsenceType, List<_TypeDay>> _typeDays(BalanceCalculator calc, int year) {
  final result = {for (final t in AbsenceType.values) t: <_TypeDay>[]};
  for (
    var d = DateTime(year, 1, 1);
    d.year == year;
    d = DateTime(d.year, d.month, d.day + 1)
  ) {
    if (!calc.settingsFor(d).workdays.contains(d.weekday)) continue;
    final a = calc.absenceFor(d);
    // Halber Feiertag: je ein halber Tag Feiertag und ggf. Abwesenheit.
    final half = calc.halfHolidayFor(d);
    if (half != null) {
      result[AbsenceType.holiday]!.add(
        _TypeDay(d, half: true, name: half.label),
      );
    }
    if (a != null) {
      result[a.type]!.add(
        _TypeDay(d, half: half != null, name: a.isHoliday ? a.label : null),
      );
    }
    // Ferien/Schließzeiten: Arbeitstage, die hineinfallen (ohne Feiertage).
    if (calc.holidayFor(d) == null && calc.closuresFor(d).isNotEmpty) {
      result[AbsenceType.closure]!.add(_TypeDay(d));
    }
  }
  return result;
}

/// Alle Tage einer Abwesenheitsart im Jahr, nach Monaten gruppiert und
/// in die Zwischenablage kopierbar.
class _TypeDaysDialog extends StatefulWidget {
  const _TypeDaysDialog({
    required this.type,
    required this.year,
    required this.days,
    required this.isGap,
  });

  final AbsenceType type;
  final int year;
  final List<_TypeDay> days;

  /// Liegt dieser Tag zwischen zwei Einträgen, gelten sie trotzdem als
  /// direkt aufeinanderfolgend (z. B. Wochenende).
  final bool Function(DateTime day) isGap;

  @override
  State<_TypeDaysDialog> createState() => _TypeDaysDialogState();
}

class _TypeDaysDialogState extends State<_TypeDaysDialog> {
  bool _copied = false;

  String get _title => '${_shortLabel(widget.type)} ${widget.year}';

  String _line(_TypeDay d) =>
      '${formatDate(d.day)}'
      '${d.name != null ? ' – ${d.name}' : ''}'
      '${d.half ? ' (halber Tag)' : ''}';

  /// Folgt [b] direkt auf [a] (nur freie Tage/Feiertage dazwischen)?
  bool _adjacent(DateTime a, DateTime b) {
    for (
      var d = DateTime(a.year, a.month, a.day + 1);
      d.isBefore(b);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      if (!widget.isGap(d)) return false;
    }
    return true;
  }

  /// Zeilen eines Monats: aufeinanderfolgende ganze Tage als Zeitraum,
  /// z. B. „06.01.2025 – 10.01.2025 (5 Tage)“. Feiertage (mit Namen) und
  /// halbe Tage stehen einzeln.
  List<String> _lines(List<_TypeDay> days) {
    bool plain(_TypeDay d) => d.name == null && !d.half;
    final out = <String>[];
    var i = 0;
    while (i < days.length) {
      var j = i;
      if (plain(days[i])) {
        while (j + 1 < days.length &&
            plain(days[j + 1]) &&
            _adjacent(days[j].day, days[j + 1].day)) {
          j++;
        }
      }
      out.add(
        j == i
            ? _line(days[i])
            : '${formatDateShort(days[i].day)} – '
                  '${formatDateShort(days[j].day)} (${j - i + 1} Tage)',
      );
      i = j + 1;
    }
    return out;
  }

  Map<int, List<_TypeDay>> get _byMonth {
    final out = <int, List<_TypeDay>>{};
    for (final d in widget.days) {
      out.putIfAbsent(d.day.month, () => []).add(d);
    }
    return out;
  }

  String _monthHeader(int month, int count) =>
      '${DateFormat.MMMM('de_DE').format(DateTime(widget.year, month))} '
      '($count)';

  String get _text {
    final b = StringBuffer('$_title: ${formatWorkdays(_sum(widget.days))}\n');
    _byMonth.forEach((m, days) {
      b.writeln();
      b.writeln(_monthHeader(m, days.length));
      for (final line in _lines(days)) {
        b.writeln(line);
      }
    });
    return b.toString();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _text));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Flache Liste aus Monatsüberschriften und Tagen, damit auch sehr
    // viele Einträge nur so weit aufgebaut werden, wie sie sichtbar sind.
    final items = <({bool header, String text})>[];
    _byMonth.forEach((m, days) {
      items.add((header: true, text: _monthHeader(m, days.length)));
      for (final line in _lines(days)) {
        items.add((header: false, text: line));
      }
    });
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          leading: const CloseButton(),
          title: Text(_title),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: widget.days.isEmpty ? null : _copy,
                icon: Icon(_copied ? Icons.check : Icons.copy),
                label: Text(_copied ? 'Kopiert' : 'Kopieren'),
              ),
            ),
          ],
        ),
        body: widget.days.isEmpty
            ? Center(child: Text('Keine Einträge in ${widget.year}.'))
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: ListView.builder(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: items.length + 1,
                    itemBuilder: (context, i) {
                      if (i == 0) {
                        return ListTile(
                          title: Text(
                            formatWorkdays(_sum(widget.days)),
                            style: theme.textTheme.titleMedium,
                          ),
                        );
                      }
                      final item = items[i - 1];
                      if (item.header) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                          child: Text(
                            item.text,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        child: Text(item.text),
                      );
                    },
                  ),
                ),
              ),
      ),
    );
  }
}

/// Kalenderwochen (Zeilen im Raster), die der Monat [month] berührt.
int _weeksIn(DateTime month) {
  final days = DateTime(month.year, month.month + 1, 0).day;
  return ((month.weekday - 1 + days) / 7).ceil();
}

/// Eine Zeile unter dem Monat: was markiert ist und an welchen Tagen.
class _MonthNote {
  _MonthNote(this.type, this.label, this.note);

  final AbsenceType type;
  final String label;

  /// Eigene Notiz der Abwesenheit.
  final String? note;

  /// Markierte Tage im Monat.
  final days = <int>{};

  /// Die Tage als Zeiträume, z. B. „5.–9., 12.“.
  String get daysText {
    final sorted = days.toList()..sort();
    final out = <String>[];
    for (var i = 0; i < sorted.length; i++) {
      final from = sorted[i];
      while (i + 1 < sorted.length && sorted[i + 1] == sorted[i] + 1) {
        i++;
      }
      out.add(from == sorted[i] ? '$from.' : '$from.–${sorted[i]}.');
    }
    return out.join(', ');
  }
}

/// Feiertage, Abwesenheiten und Ferien im Monat [month], nach Beginn
/// sortiert. Gleichartige (z. B. mehrere Krankheitstage) teilen sich eine
/// Zeile, damit die Liste kurz bleibt.
List<_MonthNote> _monthNotes(BalanceCalculator calc, DateTime month) {
  final last = DateTime(month.year, month.month + 1, 0);
  final entries = [
    for (var d = 1; d <= last.day; d++)
      ?calc.holidayFor(DateTime(month.year, month.month, d)) ??
          calc.halfHolidayFor(DateTime(month.year, month.month, d)),
    for (final a in [
      ...calc.data.absences,
      ...calc.data.closures,
      ...calc.schoolHolidaysIn(month.year),
    ])
      if (!a.from.isAfter(last) && !a.to.isBefore(month)) a,
  ];
  int from(Absence a) => a.from.isBefore(month) ? 1 : a.from.day;
  int to(Absence a) => a.to.isAfter(last) ? last.day : a.to.day;
  // Am selben Tag: Feiertag, Abwesenheit, Ferien.
  int rank(Absence a) => a.isHoliday
      ? 0
      : a.isClosure
      ? 2
      : 1;
  entries.sort((a, b) {
    final byDay = from(a).compareTo(from(b));
    return byDay != 0 ? byDay : rank(a).compareTo(rank(b));
  });

  final out = <(AbsenceType, String, String?), _MonthNote>{};
  for (final a in entries) {
    final label = a.half ? '${a.label} (halber Tag)' : a.label;
    final text = a.isNamed ? null : a.note?.trim().replaceAll('\n', ' ');
    final note = text == null || text.isEmpty ? null : text;
    out
        .putIfAbsent((a.type, label, note), () => _MonthNote(a.type, label, note))
        .days
        .addAll([for (var d = from(a); d <= to(a); d++) d]);
  }
  return out.values.toList();
}

/// Die [_MonthNote]s eines Monats, je eine Zeile mit Farbpunkt.
class _MonthNotes extends StatelessWidget {
  const _MonthNotes({required this.notes, required this.lines});

  final List<_MonthNote> notes;

  /// Platz für so viele Zeilen (mindestens die von [notes]).
  final int lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: c.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 4, top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final n in notes)
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: absenceColor(c, n.type),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: n.label,
                          style: TextStyle(color: c.onSurface),
                        ),
                        TextSpan(text: '  ${n.daysText}'),
                        if (n.note != null) TextSpan(text: ' · ${n.note}'),
                      ],
                    ),
                    style: muted,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          for (var i = notes.length; i < lines; i++) Text('', style: muted),
        ],
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.calc,
    required this.today,
    required this.selFrom,
    required this.selTo,
    required this.onOpen,
    required this.notes,
    required this.noteLines,
    required this.weeks,
    required this.tipKey,
  });

  final List<_MonthNote> notes;
  final int noteLines;

  /// Zeilen im Raster (mindestens [_weeksIn] des Monats).
  final int weeks;

  /// Schlüssel für den Tooltip eines Feiertags.
  final GlobalKey<TooltipState> Function(DateTime day) tipKey;

  /// Tag per Tastatur oder Bildschirmleser öffnen (Maus/Touch: Auswahl über
  /// das Ziehen in der Jahresansicht).
  final void Function(DateTime day) onOpen;

  final DateTime month;
  final BalanceCalculator calc;
  final DateTime today;
  final DateTime? selFrom;
  final DateTime? selTo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final lead = month.weekday - 1; // Montag zuerst
    final cells = weeks * 7;

    Widget dayCell(int i) {
      final dayNum = i - lead + 1;
      if (dayNum < 1 || dayNum > daysInMonth) return const SizedBox.shrink();
      final day = DateTime(month.year, month.month, dayNum);
      final absence = calc.absenceFor(day);
      final selected =
          selFrom != null && !day.isBefore(selFrom!) && !day.isAfter(selTo!);
      final freeDay = !calc.settingsFor(day).workdays.contains(day.weekday);

      // Wie im Datumsauswahl-Dialog: einzelne Tage als Kreis, aufeinander
      // folgende Tage einer Woche als durchgehendes Band mit runden Enden.
      final first = day.weekday == DateTime.monday || dayNum == 1;
      final last = day.weekday == DateTime.sunday || dayNum == daysInMonth;
      final prev = DateTime(day.year, day.month, day.day - 1);
      final next = DateTime(day.year, day.month, day.day + 1);
      bool inSel(DateTime d) =>
          selFrom != null && !d.isBefore(selFrom!) && !d.isAfter(selTo!);

      Color fg = freeDay
          ? c.onSurfaceVariant.withValues(alpha: 0.6)
          : c.onSurface;
      final layers = <Widget>[];
      final closures = calc.closuresFor(day);
      final closureColor = absenceColor(c, AbsenceType.closure);
      // Ferien/Schließzeit: Tönung des ganzen Feldes – darüber liegt ggf.
      // die Abwesenheit, darunter bleibt der Streifen sichtbar.
      if (closures.isNotEmpty) {
        layers.add(ColoredBox(color: closureColor.withValues(alpha: 0.22)));
      }
      if (absence != null) {
        var bg = absenceColor(c, absence.type);
        // Deckend aufhellen, damit sich Band und Kreis nicht überlagern.
        if (freeDay) {
          bg = Color.alphaBlend(bg.withValues(alpha: 0.5), c.surface);
        }
        fg = _absenceOnColor(c, absence.type);
        layers.add(
          _DayShape(
            color: bg,
            left: !first && calc.absenceFor(prev)?.id == absence.id,
            right: !last && calc.absenceFor(next)?.id == absence.id,
          ),
        );
      }
      final halfHoliday = calc.halfHolidayFor(day);
      if (halfHoliday != null) {
        layers.add(
          _DayShape(color: absenceColor(c, AbsenceType.holiday), half: true),
        );
      }
      if (selected) {
        final left = !first && inSel(prev);
        final right = !last && inSel(next);
        final edge = day == selFrom || day == selTo;
        layers.add(
          _DayShape(
            color: c.primary.withValues(alpha: 0.3),
            left: left,
            right: right,
            circle: !edge && !(left && right),
          ),
        );
        if (edge) {
          layers.add(_DayShape(color: c.primary));
          fg = c.onPrimary;
        }
      }
      if (closures.isNotEmpty) {
        layers.add(
          Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: 3,
              width: double.infinity,
              child: ColoredBox(color: closureColor),
            ),
          ),
        );
      }
      if (day == today) {
        layers.add(_DayShape(border: Border.all(color: c.primary, width: 1.5)));
      }

      Widget cell = Stack(
        fit: StackFit.expand,
        children: [
          ...layers,
          Center(
            child: Text(
              '$dayNum',
              style: theme.textTheme.bodySmall?.copyWith(
                color: fg,
                fontWeight: day == today ? FontWeight.bold : null,
              ),
            ),
          ),
        ],
      );
      final info = [
        formatDate(day),
        if (halfHoliday != null) '${halfHoliday.label} (halber Feiertag)',
        if (absence != null)
          '${absence.label}${halfHoliday != null ? ' (halber Tag)' : ''}'
              '${!absence.isHoliday && absence.note != null ? ' · ${absence.note}' : ''}',
        for (final cl in closures)
          cl.note != null ? '${cl.note} (${cl.type.label})' : cl.type.label,
      ];
      if (absence != null || halfHoliday != null || closures.isNotEmpty) {
        cell = Tooltip(
          key: halfHoliday != null || (absence?.isHoliday ?? false)
              ? tipKey(day)
              : null,
          // Über dem Tag, sonst verdeckt ihn der Finger.
          preferBelow: false,
          message: info.join('\n'),
          triggerMode: TooltipTriggerMode.manual,
          waitDuration: const Duration(milliseconds: 400),
          child: cell,
        );
      }
      return MetaData(
        metaData: _DayTag(day),
        behavior: HitTestBehavior.opaque,
        child: _DayFocus(
          label: [
            ...info,
            if (freeDay && absence == null) 'frei',
          ].join(', '),
          onOpen: () => onOpen(day),
          child: cell,
        ),
      );
    }

    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(
                DateFormat.MMMM('de_DE').format(month),
                style: theme.textTheme.titleSmall,
              ),
            ),
            GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.15,
              children: [
                for (var w = 0; w < 7; w++)
                  Center(
                    child: Text(
                      weekdayShort[w],
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                  ),
                for (var i = 0; i < cells; i++) dayCell(i),
              ],
            ),
            if (noteLines > 0) _MonthNotes(notes: notes, lines: noteLines),
          ],
        ),
      ),
    );
  }
}

/// Tageszelle für Tastatur und Bildschirmleser: fokussierbar (Tab), mit
/// Enter/Leertaste zu öffnen und mit Datum und Abwesenheit beschriftet.
class _DayFocus extends StatelessWidget {
  const _DayFocus({
    required this.label,
    required this.onOpen,
    required this.child,
  });

  final String label;
  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onOpen,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            onOpen();
            return null;
          }),
        },
        child: Builder(
          builder: (context) => Focus.of(context).hasFocus
              ? DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border.all(color: c.primary, width: 2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: child,
                )
              : child,
        ),
      ),
    );
  }
}
