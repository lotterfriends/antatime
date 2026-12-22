import 'package:antatime/app_state.dart';
import 'package:antatime/main.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/vacation_planner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  Future<AppState> open(WidgetTester tester, Size size,
      {double textScale = 1}) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late AppState state;
    await tester.runAsync(() async {
      await initializeDateFormatting('de_DE');
      final repo = Repository();
      final data = await repo.load();
      data.settings.federalState = FederalState.ni;
      data.settings.schoolHolidayState = FederalState.ni;
      // Ohne Übertrag aus diesem Jahr: nur der Anspruch des nächsten.
      data.settings.vacationCarryOver = {DateTime.now().year + 1: 0};
      await repo.saveAll(data);
      state = AppState(repo, await repo.load());
    });
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: const AnTaTimeApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Abwesend').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Urlaub vorschlagen'));
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('Urlaub vorschlagen: nächstes Jahr, Schalter, Eintragen',
      (tester) async {
    final state = await open(tester, const Size(800, 3000));
    final next = DateTime.now().year + 1;
    await tester.tap(find.text('$next'));
    await tester.pumpAndSettle();

    expect(find.textContaining('0 Tage eingetragen · 30 Tage offen'),
        findsOneWidget);
    expect(find.text('Eintragen'), findsWidgets);

    // Der Schalter für Ferien ändert die Vorschläge.
    final withClosures = suggestVacation(state.calc, year: next, budget: 30);
    final without = suggestVacation(state.calc,
        year: next, budget: 30, preferClosures: false);
    expect(find.text('Eintragen'),
        findsNWidgets(withClosures.suggestions.length));
    await tester.tap(find.text('Optionen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ferien und Schließzeiten bevorzugen'));
    await tester.pumpAndSettle();
    expect(find.text('Eintragen'), findsNWidgets(without.suggestions.length));

    // Weniger Anspruch (im Urlaubskonto): weniger offen.
    await tester.runAsync(() => state.setVacationDays(next, 29));
    await tester.pumpAndSettle();
    expect(find.textContaining('29 Tage offen'), findsOneWidget);
    expect(find.textContaining('Resturlaub $next: 29 Tage'), findsOneWidget);

    // Ersten Vorschlag eintragen.
    final first = suggestVacation(state.calc,
            year: next, budget: 29, preferClosures: false)
        .suggestions
        .first;
    await tester.runAsync(() async {
      await tester.tap(find.text('Eintragen').first);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    final vacations = state.data.absences
        .where((a) => a.type == AbsenceType.vacation)
        .toList();
    expect(vacations.map((a) => (from: a.from, to: a.to)).toSet(),
        first.ranges.toSet());
    expect(plannedVacationDays(state.calc, next), first.vacationDays);
    expect(find.textContaining('eingetragen ·'), findsOneWidget);
  });

  testWidgets('Urlaub vorschlagen passt auf ein schmales Handy mit großer '
      'Schrift', (tester) async {
    await open(tester, const Size(360, 3000), textScale: 1.5);
    await tester.tap(find.text('${DateTime.now().year + 1}'));
    await tester.pumpAndSettle();
    expect(find.text('Eintragen'), findsWidgets);
    await tester.tap(find.text('Optionen'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
