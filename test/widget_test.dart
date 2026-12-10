import 'package:antatime/app_state.dart';
import 'package:antatime/main.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/widgets/hours_gauge.dart';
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

  testWidgets('App startet, Start/Pause und alle Seiten rendern',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    late AppState state;
    await tester.runAsync(() async {
      await initializeDateFormatting('de_DE');
      final repo = Repository();
      final data = await repo.load();
      state = AppState(repo, data);
    });

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const AnTaTimeApp(),
    ));
    await tester.pump();

    expect(find.text('AnTaTime'), findsWidgets);
    expect(find.text('Stundenkonto'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    // Bildschirmleser: der Knopf ist beschriftet.
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Arbeitszeit starten'), findsOneWidget);
    semantics.dispose();

    await tester.runAsync(() => state.toggle());
    await tester.pump();
    expect(state.isRunning, isTrue);
    expect(find.text('Pause'), findsOneWidget);

    await tester.runAsync(() => state.toggle());
    await tester.pump();
    expect(state.isRunning, isFalse);
    expect(state.data.sessions, hasLength(1));

    for (final tab in ['Verlauf', 'Abwesend', 'Einstellungen', 'Heute']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
    }

    // Stundenkonto antippen: Ringe um den Knopf und Zeilen je Zeitraum.
    expect(find.text('Monat'), findsNothing);
    await tester.tap(find.text('Stundenkonto'));
    await tester.pumpAndSettle();
    for (final label in ['Heute', 'Woche', 'Monat']) {
      expect(find.text(label), findsWidgets);
    }
    expect(tester.getSize(find.byType(HoursGauge)).width, greaterThan(120));
    // Ausblenden läuft rückwärts: Ringe und Zeilen sind unterwegs noch da.
    await tester.tap(find.text('Stundenkonto'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Monat'), findsOneWidget);
    expect(tester.getSize(find.byType(HoursGauge)).width,
        allOf(greaterThan(120), lessThan(192)));
    await tester.pumpAndSettle();
    expect(find.text('Monat'), findsNothing);
    expect(tester.getSize(find.byType(HoursGauge)).width, 120);

    // Nacherfassen-Dialog öffnen.
    await tester.scrollUntilVisible(find.text('Nacherfassen'), 100,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nacherfassen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Arbeitszeit'));
    await tester.pumpAndSettle();
    expect(find.text('Arbeitszeit nacherfassen'), findsWidgets);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();

    // Pause nacherfassen: Vorschlag in der Mitte der Arbeitszeit, das
    // Ergebnis steht gleich darunter, gespeichert wird erst auf Knopfdruck.
    final start = DateTime.now().subtract(const Duration(hours: 4));
    await tester.runAsync(() async {
      await state.deleteSession(state.data.sessions.single.id);
      expect(
          await state.upsertSession(WorkSession(
              id: 'lang',
              start: start,
              end: start.add(const Duration(hours: 2)))),
          isNull);
    });
    await tester.pump();
    // Aus „Arbeitszeit bearbeiten“ direkt zur Pause dieser Arbeitszeit.
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byIcon(Icons.work_outline), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.work_outline));
    await tester.pumpAndSettle();
    expect(find.text('Arbeitszeit bearbeiten'), findsOneWidget);
    await tester.ensureVisible(find.text('Pause eintragen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pause eintragen'));
    await tester.pumpAndSettle();
    expect(find.text('Arbeitszeit bearbeiten'), findsNothing);
    expect(find.text('Pause nacherfassen'), findsOneWidget);
    expect(find.textContaining('Mitte dieser Arbeitszeit'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Nacherfassen'), 100,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nacherfassen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Vorschlag'), findsOneWidget);
    expect(find.text('2:00 → 1:30'), findsOneWidget);
    // Schnellwahl der Länge: Das Ergebnis folgt sofort.
    await tester.tap(find.text('45 min'));
    await tester.pumpAndSettle();
    expect(find.text('2:00 → 1:15'), findsOneWidget);
    expect(find.textContaining('Vorschlag'), findsNothing);
    await tester.tap(find.text('30 min'));
    await tester.pumpAndSettle();
    expect(state.data.sessions, hasLength(1));
    await tester.ensureVisible(find.text('Pause speichern'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Pause speichern'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('Pause nacherfassen'), findsNothing);
    expect(state.data.sessions, hasLength(2));

    // Die Pause ist eine eigene Zeile; Antippen öffnet sie zum Ändern.
    final pauseRow = find.textContaining(RegExp(r'^Pause \d'));
    await tester.scrollUntilVisible(pauseRow, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(pauseRow);
    await tester.pumpAndSettle();
    expect(find.text('Pause bearbeiten'), findsOneWidget);
    expect(find.text('1:30 → 1:30'), findsOneWidget);
    await tester.tap(find.text('15 min'));
    await tester.pumpAndSettle();
    expect(find.text('1:30 → 1:45'), findsOneWidget);
    await tester.ensureVisible(find.text('Speichern'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Speichern'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('Pause bearbeiten'), findsNothing);
    final parts = state.data.sessions;
    expect(parts[1].start.difference(parts[0].end!),
        const Duration(minutes: 15));

    // Öffnen und unverändert speichern lässt die Zeiten, wie sie sind –
    // auch ihre Sekunden (die Felder kennen nur Minuten).
    await tester.runAsync(() async {
      final exact = [for (final s in state.data.sessions) s.copy()];
      exact[0].end = exact[0].end!.add(const Duration(seconds: 42));
      exact[1].start = exact[1].start.add(const Duration(seconds: 17));
      await state.deleteSession(exact[1].id);
      expect(await state.upsertSession(exact[0]), isNull);
      expect(await state.upsertSession(exact[1]), isNull);
    });
    await tester.pumpAndSettle();
    final exactEnd = state.data.sessions[0].end!;
    final exactStart = state.data.sessions[1].start;
    expect(exactEnd.second, 42);
    await tester.scrollUntilVisible(pauseRow, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(pauseRow);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Speichern'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Speichern'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('Pause bearbeiten'), findsNothing);
    expect(state.data.sessions[0].end, exactEnd);
    expect(state.data.sessions[1].start, exactStart);

    // Laufende Pause: Ihr Beginn lässt sich vorverlegen.
    final end = parts[1].end!;
    final since = find.textContaining('Pause seit');
    await tester.scrollUntilVisible(since, -200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(since);
    await tester.pumpAndSettle();
    // Der Menüeintrag löst erst nach dem Schließen des Menüs aus.
    await tester.tap(find.textContaining('10 min früher'));
    await tester.runAsync(() async {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(state.data.sessions.last.end,
        end.subtract(const Duration(minutes: 10)));

    state.dispose();
  });
}
