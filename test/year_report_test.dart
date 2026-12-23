import 'package:antatime/app_state.dart';
import 'package:antatime/balance.dart';
import 'package:antatime/main.dart';
import 'package:antatime/models.dart';
import 'package:antatime/project_report.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/widgets/balance_chart.dart';
import 'package:antatime/year_report.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

WorkSession _s(DateTime start, DateTime end, [String? project]) =>
    WorkSession(id: newId(), start: start, end: end, projectId: project);

AppData _data(List<WorkSession> sessions, Settings settings) => AppData(
      sessions: sessions,
      absences: [],
      settings: settings,
      projects: [
        Project(id: 'p1', name: 'Webshop'),
        Project(id: 'p2', name: 'Support'),
      ],
    );

void main() {
  // Montag, 2. November 2026
  final mon = DateTime(2026, 11, 2);
  DateTime at(int day, int h, [int m = 0]) => DateTime(2026, 11, day, h, m);

  test('Kontoverlauf ab Erfassungsbeginn, endet beim Stundenkonto', () {
    final calc = BalanceCalculator(
      _data([
        _s(at(2, 8), at(2, 17)), // +1
        _s(at(3, 8), at(3, 14)), // −2
        _s(at(4, 8), at(4, 10)), // heute, zählt noch nicht negativ
      ], Settings(startDate: mon, startBalanceMinutes: 90)),
      at(4, 10),
    );
    final r = buildYearReport(calc, 2026);
    expect(r.firstDay, mon);
    expect(r.openingBalance, const Duration(minutes: 90));
    expect(r.balances, const [
      Duration(minutes: 150),
      Duration(minutes: 30),
      Duration(minutes: 30),
    ]);
    expect(r.closingBalance, calc.balance());
    expect(r.diff, const Duration(hours: -1));
    expect(r.worked, const Duration(hours: 17));
    expect(r.months, hasLength(11));
    expect(r.months[9].balance, isNull);
    expect(r.months[10].diff, const Duration(hours: -1));
    expect(r.months[10].balance, const Duration(minutes: 30));
  });

  test('Jahreswechsel: Endstand ist der Anfangsstand des nächsten Jahres', () {
    final calc = BalanceCalculator(
      _data([_s(at(2, 8), at(2, 20))], Settings(startDate: mon)),
      DateTime(2027, 2, 10, 12),
    );
    final last = buildYearReport(calc, 2026);
    final next = buildYearReport(calc, 2027);
    expect(last.balances, hasLength(60));
    expect(last.closingBalance, next.openingBalance);
    expect(next.firstDay, DateTime(2027));
    expect(next.months, hasLength(2));
    expect(next.closingBalance, calc.balance());
    expect(next.averages, isNull);
  });

  test('Vor dem Erfassungsbeginn gibt es Stunden, aber kein Konto', () {
    final data = _data([
      _s(DateTime(2025, 6, 2, 8), DateTime(2025, 6, 2, 12)),
    ], Settings(startDate: mon));
    final r = buildYearReport(BalanceCalculator(data, at(4, 10)), 2025);
    expect(firstReportYear(data), 2025);
    expect(r.worked, const Duration(hours: 4));
    expect(r.balances, isEmpty);
    expect(r.months.every((m) => m.balance == null), isTrue);
  });

  test('Durchschnitt ohne heute, mit Pausen', () {
    final calc = BalanceCalculator(
      _data([
        _s(at(2, 8), at(2, 12)),
        _s(at(2, 13), at(2, 17)),
        _s(at(3, 9), at(3, 15)),
        _s(at(4, 5), at(4, 6)),
      ], Settings(startDate: mon)),
      at(4, 10),
    );
    final a = buildYearReport(calc, 2026).averages!;
    expect(a.days, 2);
    expect(a.worked, const Duration(hours: 7));
    expect(a.breaks, const Duration(minutes: 30));
    expect(a.startMinutes, 8 * 60 + 30);
    expect(a.endMinutes, 16 * 60);
  });

  test('Feierabend nach Mitternacht zählt zum Tag des Beginns', () {
    final calc = BalanceCalculator(
      _data([
        _s(at(2, 18), at(3, 1)),
        _s(at(4, 18), at(5, 2)),
      ], Settings(startDate: mon)),
      at(9, 10),
    );
    final a = buildYearReport(calc, 2026).averages!;
    expect(a.startMinutes, 18 * 60);
    expect(a.endMinutes, 90);
    expect(a.days, 2);
    expect(a.worked, const Duration(hours: 7, minutes: 30));
  });

  test('Nachtschichten: Pause nach Mitternacht, Freizeit ist keine Pause', () {
    final calc = BalanceCalculator(
      _data([
        for (var d = 2; d <= 4; d++) ...[
          _s(at(d, 22), at(d + 1, 2)),
          _s(at(d + 1, 2, 30), at(d + 1, 6)),
        ],
      ], Settings(startDate: mon)),
      at(9, 10),
    );
    final a = buildYearReport(calc, 2026).averages!;
    expect(a.days, 3);
    expect(a.worked, const Duration(hours: 7, minutes: 30));
    expect(a.breaks, const Duration(minutes: 30));
    expect(a.startMinutes, 22 * 60);
    expect(a.endMinutes, 6 * 60);
  });

  test('Schicht über den Jahreswechsel zählt ganz zum alten Jahr', () {
    final calc = BalanceCalculator(
      _data([_s(DateTime(2026, 12, 31, 22), DateTime(2027, 1, 1, 6))],
          Settings(startDate: mon)),
      DateTime(2027, 1, 5, 10),
    );
    expect(buildYearReport(calc, 2026).averages!.worked,
        const Duration(hours: 8));
    expect(buildYearReport(calc, 2027).averages, isNull);
  });

  test('Laufende Arbeit über Mitternacht zählt beim Projekt nur einmal', () {
    final calc = BalanceCalculator(
      _data([WorkSession(id: 'x', start: at(2, 22), projectId: 'p1')],
          Settings(startDate: mon)),
      at(3, 6),
    );
    final r = buildYearReport(calc, 2026);
    expect(r.worked, const Duration(hours: 8));
    expect(r.byProject.single.worked, const Duration(hours: 8));
    expect(r.averages, isNull);
  });

  test('Projekte: größtes zuerst, Pausenabzug wie im Projektbericht', () {
    final data = _data([
      _s(at(2, 8), at(2, 11), 'p1'),
      _s(at(2, 11), at(2, 18), 'p2'),
      _s(at(3, 8), at(3, 10), 'gelöscht'),
      _s(at(3, 10), at(3, 11)),
    ], Settings(
        startDate: mon,
        labourLaw: true,
        labourLawDeductBreaks: true,
        projectBooking: true));
    final now = at(9, 10);
    final r = buildYearReport(BalanceCalculator(data, now), 2026);
    final month = buildProjectReport(data, mon, const ProjectReportScope.all(),
        now: now);
    expect(month.deducted, isTrue);
    expect([for (final p in r.byProject) p.id], ['p2', null, 'p1']);
    expect({
      for (final p in r.byProject) data.projectName(p.id): p.worked,
    }, month.byProject);
  });

  group('Ansicht', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
    });

    final lastYear = DateTime.now().year - 1;

    Future<void> open(WidgetTester tester, Size size,
        {double textScale = 1}) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late AppState state;
      await tester.runAsync(() async {
        await initializeDateFormatting('de_DE');
        final repo = Repository();
        await repo.saveAll(_data([
          _s(DateTime(lastYear, 3, 4, 8), DateTime(lastYear, 3, 4, 16), 'p1'),
          _s(DateTime(lastYear, 3, 5, 8), DateTime(lastYear, 3, 5, 10), 'p2'),
        ], Settings(startDate: DateTime(lastYear), projectBooking: true)));
        state = AppState(repo, await repo.load());
      });
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state,
        child: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: const AnTaTimeApp(),
        ),
      ));
      await tester.pump();
      await tester.tap(find.text('Verlauf').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Jahresauswertung'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Vorheriges Jahr'));
      await tester.pumpAndSettle();
    }

    testWidgets('Blättern, Tag im Diagramm wählen, Monat öffnen',
        (tester) async {
      await open(tester, const Size(400, 1600));
      expect(find.text('$lastYear'), findsOneWidget);
      expect(find.text('Gearbeitet: 10:00 h'), findsOneWidget);
      expect(find.text('Webshop'), findsOneWidget);
      expect(find.text('8:00 h · 80 %'), findsOneWidget);
      // Davor gibt es nichts mehr.
      expect(
          tester
              .widget<IconButton>(find.ancestor(
                  of: find.byIcon(Icons.chevron_left),
                  matching: find.byType(IconButton)))
              .onPressed,
          isNull);

      expect(find.text('am 31.12.$lastYear'), findsOneWidget);
      final chart = tester.getRect(find.descendant(
          of: find.byType(BalanceChart), matching: find.byType(MouseRegion)));
      await tester.tapAt(Offset(chart.left + 1, chart.center.dy));
      await tester.pumpAndSettle();
      expect(find.text('am 01.01.$lastYear'), findsOneWidget);

      await tester.tap(find.text('Mär'));
      await tester.pumpAndSettle();
      expect(find.text('März $lastYear'), findsOneWidget);
    });

    testWidgets('Passt auf schmale Handys mit großer Schrift', (tester) async {
      await open(tester, const Size(320, 600), textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });
}
