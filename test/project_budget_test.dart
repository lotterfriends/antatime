import 'package:antatime/app_state.dart';
import 'package:antatime/balance.dart';
import 'package:antatime/main.dart';
import 'package:antatime/models.dart';
import 'package:antatime/project_budget.dart';
import 'package:antatime/project_report.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/screens/projects_screen.dart';
import 'package:antatime/sync/sync_records.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

WorkSession _s(String id, DateTime start, DateTime? end, [String? project]) =>
    WorkSession(id: id, start: start, end: end, projectId: project);

AppData _data(List<WorkSession> sessions,
        {Map<String, int>? budgets, bool deduct = false}) =>
    AppData(
      sessions: sessions,
      absences: [],
      settings: Settings(
        startDate: DateTime(2026, 1, 1),
        projectBooking: true,
        projectBudgeting: true,
        projectBudgets: budgets ?? {'p1': 600},
        labourLaw: deduct,
        labourLawDeductBreaks: deduct,
      ),
      projects: [
        Project(id: 'p1', name: 'Webshop'),
        Project(id: 'p2', name: 'Intern'),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    await initializeDateFormatting('de_DE');
  });

  test('Einstellung: nur gespeichert, wenn gesetzt; Ungültiges übergangen',
      () {
    expect(Settings().toJson().containsKey('projectBudgets'), isFalse);
    final s = Settings.fromJson({
      'projectBudgets': {'b': 60, 'a': 2400, 'c': 0, 'd': -5, 'e': 'x'},
    });
    expect(s.projectBudgets, {'a': 2400, 'b': 60});
    // Kanonisch sortiert, damit der Sync-Vergleich stabil ist.
    expect((s.toJson()['projectBudgets'] as Map).keys, ['a', 'b']);
  });

  test('Sync: eigener Datensatz', () {
    final d = _data([]);
    expect(recordsOf(d)['c:projectBudgets'], '{"p1":600}');
    final other = _data([], budgets: {});
    applyRecord(other, 'c:projectBudgets', {'p1': 600});
    expect(other.budgetOf('p1'), const Duration(hours: 10));
    expect(SyncState.schema, greaterThanOrEqualTo(8));
  });

  test('Kein Budget: Standardprojekt, gelöscht, Projekte aus', () {
    final d = _data([], budgets: {'p1': 600, 'weg': 60});
    expect(d.budgetOf(null), isNull);
    expect(d.budgetOf('p2'), isNull);
    expect(d.budgetOf('weg'), isNull);
    d.settings.projectBooking = false;
    expect(d.budgetOf('p1'), isNull);
  });

  test('Verbrauch: über Monate, Mitternacht und laufende Zeit', () {
    final now = DateTime(2026, 12, 23, 10);
    final d = _data([
      _s('a', DateTime(2026, 10, 1, 8), DateTime(2026, 10, 1, 10), 'p1'),
      _s('b', DateTime(2026, 11, 2, 22), DateTime(2026, 11, 3, 1), 'p1'),
      _s('c', DateTime(2026, 11, 4, 8), DateTime(2026, 11, 4, 9), 'p2'),
      _s('d', DateTime(2026, 11, 5, 8), DateTime(2026, 11, 5, 9), 'weg'),
      _s('e', DateTime(2026, 12, 23, 9), null, 'p1'),
    ]);
    final calc = BalanceCalculator(d, now);
    final usage = projectUsage(calc);
    expect(usage['p1'], const Duration(hours: 6));
    expect(usage['p2'], const Duration(hours: 1));
    // Gelöschte Projekte zählen zum Standardprojekt.
    expect(usage[null], const Duration(hours: 1));
    // Bis gestern und ab heute ergeben zusammen dasselbe.
    final today = DateTime(2026, 12, 23);
    expect(projectUsage(calc, before: today)['p1'], const Duration(hours: 5));
    expect(projectUsage(calc, from: today), {'p1': const Duration(hours: 1)});
  });

  test('Verbrauch passt mit Pausenabzug zum Projektbericht', () {
    final d = _data([
      _s('a', DateTime(2026, 11, 2, 8), DateTime(2026, 11, 2, 12), 'p1'),
      _s('b', DateTime(2026, 11, 2, 12), DateTime(2026, 11, 2, 16), 'p2'),
    ], deduct: true);
    final now = DateTime(2026, 11, 30);
    final report = buildProjectReport(
        d, DateTime(2026, 11), const ProjectReportScope.project('p1'),
        now: now);
    final calc = BalanceCalculator(d, now);
    final usage = projectUsage(calc);
    expect(usage['p1'], report.total);
    expect(usage['p1'], const Duration(hours: 3, minutes: 45));
    // Android zählt, was erfasst ist, abzüglich des bisherigen Abzugs.
    expect(budgetReminders(calc, usage), {
      'p1': {
        'budget': const Duration(hours: 10).inMilliseconds,
        'warn': const Duration(hours: 9).inMilliseconds,
        'deducted': const Duration(minutes: 15).inMilliseconds,
      },
    });
  });

  test('Texte und Grenzen', () {
    BudgetStatus at(int minutes) => BudgetStatus(
        budget: const Duration(hours: 40), used: Duration(minutes: minutes));
    expect(at(32 * 60).text, '32 von 40 Stunden verbraucht');
    expect(at(32 * 60 + 5).text, '32:05 von 40 Stunden verbraucht');
    expect(at(36 * 60 - 1).hint, isNull);
    expect(at(36 * 60).hint, 'Budget fast verbraucht – noch 4:00 h');
    expect(at(40 * 60).exceeded, isFalse);
    expect(at(41 * 60 + 30).hint, 'Budget um 1:30 h überschritten');
    expect(at(80 * 60).fraction, 1);
  });

  test('Zeitpunkt der Warnung: 90 % des laufenden Projekts', () {
    final now = DateTime(2026, 11, 3, 9);
    List<WorkSession> sessions(String project) => [
          _s('a', DateTime(2026, 11, 2, 8), DateTime(2026, 11, 2, 14), 'p1'),
          _s('b', DateTime(2026, 11, 3, 8), null, project),
        ];
    DateTime? at(AppData d) {
      final calc = BalanceCalculator(d, now);
      return budgetWarningAt(calc, projectUsage(calc));
    }

    // 6 h + 1 h, Warnung bei 9 von 10 h.
    expect(at(_data(sessions('p1'))), DateTime(2026, 11, 3, 11));
    expect(at(_data(sessions('p2'))), isNull);
    expect(at(_data(sessions('p1').take(1).toList())), isNull);
    // Schon so weit.
    expect(at(_data(sessions('p1'), budgets: {'p1': 420})), isNull);
    expect(budgetWarningText(_data([]), 'p1'),
        '„Webshop“: 9 von 10 Stunden verbraucht');
  });

  Future<AppState> state(WidgetTester tester, AppData data) async {
    await tester.binding.setSurfaceSize(const Size(500, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late AppState state;
    await tester.runAsync(() async {
      final repo = Repository();
      await repo.saveAll(data);
      state = AppState(repo, await repo.load());
    });
    return state;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('Schalter: standardmäßig aus, Budgets bleiben gespeichert',
      (tester) async {
    expect(Settings().projectBudgeting, isFalse);
    expect(Settings.fromJson({}).projectBudgeting, isFalse);
    final s = await state(
        tester, _data([])..settings.projectBudgeting = false);
    expect(s.data.budgetOf('p1'), isNull);
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: s, child: const MaterialApp(home: ProjectsScreen())));
    expect(find.textContaining('verbraucht'), findsNothing);
    await tester.tap(find.text('Webshop'));
    await tester.pumpAndSettle();
    expect(find.text('Stundenbudget (optional)'), findsNothing);
    // Umbenennen lässt das verborgene Budget stehen.
    await tester.enterText(find.byType(TextField), 'Shop');
    await tester.tap(find.text('Speichern'));
    await settle(tester);
    expect(s.data.projectName('p1'), 'Shop');
    expect(s.data.settings.projectBudgets, {'p1': 600});

    await tester.tap(find.text('Optionen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stundenbudgets'));
    await settle(tester);
    expect(s.data.settings.projectBudgeting, isTrue);
    await tester.tap(find.text('Projekte').last);
    await tester.pumpAndSettle();
    expect(find.text('0 von 10 Stunden verbraucht'), findsOneWidget);
  });

  testWidgets('Bearbeiten: eintragen, ungültig, entfernen', (tester) async {
    final s = await state(tester, _data([], budgets: {}));
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: s, child: const MaterialApp(home: ProjectsScreen())));
    final field = find.widgetWithText(TextField, 'Stundenbudget (optional)');

    await tester.tap(find.text('Webshop'));
    await tester.pumpAndSettle();
    await tester.enterText(field, '1:99');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Stunden eingeben, z. B. 40 oder 37:30.'), findsOneWidget);
    await tester.enterText(field, '37:30');
    await tester.tap(find.text('Speichern'));
    await settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(s.data.settings.projectBudgets, {'p1': 2250});
    expect(find.text('0 von 37:30 Stunden verbraucht'), findsOneWidget);

    // Umbenennen lässt es stehen, Leeren entfernt es.
    await tester.tap(find.text('Webshop'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Shop');
    await tester.tap(find.text('Speichern'));
    await settle(tester);
    expect(s.data.projectName('p1'), 'Shop');
    expect(s.data.settings.projectBudgets, {'p1': 2250});
    await tester.tap(find.text('Shop'));
    await tester.pumpAndSettle();
    expect(find.text('37:30'), findsOneWidget);
    await tester.enterText(field, '');
    await tester.tap(find.text('Speichern'));
    await settle(tester);
    expect(s.data.settings.projectBudgets, isEmpty);
    expect(find.textContaining('verbraucht'), findsNothing);
  });

  testWidgets('Startseite: Stand und Hinweis beim laufenden Projekt',
      (tester) async {
    final now = DateTime.now();
    final d = DateTime(now.year, now.month, now.day - 3, 8);
    final s = await state(
        tester,
        _data([
          _s('a', d, d.add(const Duration(hours: 9, minutes: 10)), 'p1'),
          _s('b', now, null, 'p1'),
        ]));
    await tester.pumpWidget(
        ChangeNotifierProvider.value(value: s, child: const AnTaTimeApp()));
    await tester.pump();
    expect(find.text('9:10 von 10 Stunden verbraucht'), findsOneWidget);
    expect(find.textContaining('Budget fast verbraucht'), findsOneWidget);
  });
}
