import 'package:antatime/app_state.dart';
import 'package:antatime/main.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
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

  /// Startseite mit den Projekten „Kunde A“ und „Angebot“.
  Future<AppState> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late AppState state;
    await tester.runAsync(() async {
      await initializeDateFormatting('de_DE');
      final repo = Repository();
      final data = await repo.load();
      data.settings.projectBooking = true;
      data.projects
        ..add(Project(id: 'p1', name: 'Kunde A'))
        ..add(Project(id: 'p2', name: 'Angebot'));
      await repo.saveAll(data);
      state = AppState(repo, await repo.load());
    });
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: state, child: const AnTaTimeApp()),
    );
    await tester.pump();
    return state;
  }

  Future<void> openPicker(WidgetTester tester, String tooltip) async {
    await tester.tap(find.byTooltip(tooltip));
    await tester.pumpAndSettle();
  }

  /// Wartet, bis [AppState.toggle] bzw. [AppState.switchProject] fertig ist.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  testWidgets('Play-Symbol startet gleich im Projekt', (tester) async {
    final state = await open(tester);
    await openPicker(tester, 'Projekt für den nächsten Start wählen');

    // Jedes Projekt hat ein Play-Symbol, auch das Standardprojekt.
    expect(find.byTooltip('Starten in Allgemein'), findsOneWidget);
    expect(find.byTooltip('Starten in Kunde A'), findsOneWidget);
    expect(find.byTooltip('Starten in Angebot'), findsOneWidget);

    await tester.tap(find.byTooltip('Starten in Angebot'));
    await settle(tester);

    expect(find.byType(SimpleDialog), findsNothing);
    expect(state.data.running, isNotNull);
    expect(state.data.running!.projectId, 'p2');
  });

  testWidgets('Tipp auf die Zeile wählt nur aus', (tester) async {
    final state = await open(tester);
    await openPicker(tester, 'Projekt für den nächsten Start wählen');

    await tester.tap(find.text('Kunde A'));
    await settle(tester);

    expect(find.byType(SimpleDialog), findsNothing);
    expect(state.data.running, isNull);
    expect(find.widgetWithText(ActionChip, 'Kunde A'), findsOneWidget);
  });

  testWidgets('Läuft die Arbeitszeit, kein Play-Symbol', (tester) async {
    final state = await open(tester);
    await tester.runAsync(() => state.toggle(to: true));
    await tester.pumpAndSettle();
    await openPicker(tester, 'Projekt wechseln');

    expect(find.text('Projekt wechseln'), findsWidgets);
    expect(find.byIcon(Icons.play_arrow), findsNothing);

    // Tippen wechselt weiter das Projekt.
    await tester.tap(find.text('Kunde A'));
    await settle(tester);
    expect(state.data.running!.projectId, 'p1');
  });
}
