import 'dart:convert';

import 'package:antatime/app_state.dart';
import 'package:antatime/ics_export.dart';
import 'package:antatime/main.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/widgets/ics_export_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  Absence absence(String id, AbsenceType type, DateTime from, DateTime to,
          [String? note]) =>
      Absence(id: id, type: type, from: from, to: to, note: note);

  final now = DateTime.utc(2026, 12, 23, 5, 46, 7);

  test('Ganztägiger Termin, Ende ist der Tag danach', () {
    final ics = exportIcs([
      absence('u1', AbsenceType.vacation, DateTime(2026, 12, 28),
          DateTime(2026, 12, 31), 'Ski'),
    ], now: now);

    expect(ics, startsWith('BEGIN:VCALENDAR\r\nVERSION:2.0\r\n'));
    expect(ics, endsWith('END:VEVENT\r\nEND:VCALENDAR\r\n'));
    expect(ics, contains('UID:u1@antatime\r\n'));
    expect(ics, contains('DTSTAMP:20261223T054607Z\r\n'));
    expect(ics, contains('DTSTART;VALUE=DATE:20261228\r\n'));
    expect(ics, contains('DTEND;VALUE=DATE:20270101\r\n'));
    expect(ics, contains('SUMMARY:Urlaub\r\n'));
    // Notizen nur auf Wunsch.
    expect(ics, isNot(contains('Ski')));
  });

  test('Späterer Export hat dieselbe Kennung und eine höhere Fassung', () {
    int sequence(DateTime now) => int.parse(RegExp(r'SEQUENCE:(\d+)')
        .firstMatch(exportIcs([
          absence('u1', AbsenceType.vacation, DateTime(2026, 12, 28),
              DateTime(2026, 12, 28)),
        ], now: now))!
        .group(1)!);
    final first = sequence(now);
    expect(sequence(now.add(const Duration(minutes: 1))), first + 1);
    // Muss in 32 Bit passen.
    expect(first, lessThan(1 << 31));
  });

  test('Notizen: Sonderzeichen maskiert, lange Zeilen umgebrochen', () {
    final note = 'Büro; Müller, Köln\\Bonn\nEND:VEVENT ${'äö😀' * 40}';
    final ics = exportIcs([
      absence('u1', AbsenceType.other, DateTime(2026, 12, 28),
          DateTime(2026, 12, 28), note),
    ], notes: true, now: now);

    for (final line in ics.split('\r\n')) {
      expect(utf8.encode(line).length, lessThanOrEqualTo(75));
    }
    expect('END:VEVENT\r\n'.allMatches(ics), hasLength(1));
    expect(
        ics.replaceAll('\r\n ', ''),
        contains(r'DESCRIPTION:Büro\; Müller\, Köln\\Bonn\nEND:VEVENT '
            '${'äö😀' * 40}\r\n'));
  });

  test('Schließzeit: Name im Titel, blockiert den Tag nicht', () {
    final ics = exportIcs([
      absence('k', AbsenceType.closure, DateTime(2026, 12, 28),
          DateTime(2026, 12, 28), 'Kita geschlossen'),
    ], notes: true, now: now);
    expect(ics, contains('SUMMARY:Kita geschlossen\r\n'));
    expect(ics, contains('TRANSP:TRANSPARENT\r\n'));
    expect(ics, isNot(contains('DESCRIPTION')));
  });

  testWidgets('Dialog: ohne Krankheit und Vergangenes, beides wählbar',
      (tester) async {
    ({List<Absence> absences, bool notes})? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showDialog(
            context: context,
            builder: (_) => IcsExportDialog(
              today: DateTime(2026, 12, 23),
              absences: [
                absence('alt', AbsenceType.vacation, DateTime(2026, 8, 3),
                    DateTime(2026, 8, 7)),
                // Läuft heute noch.
                absence('neu', AbsenceType.vacation, DateTime(2026, 12, 21),
                    DateTime(2026, 12, 23)),
                absence('krank', AbsenceType.sick, DateTime(2026, 12, 24),
                    DateTime(2026, 12, 24)),
              ],
            ),
          ),
          child: const Text('Öffnen'),
        ),
      ),
    ));

    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();
    // Arten ohne Einträge stehen nicht zur Wahl.
    expect(find.text('Überstundenabbau'), findsNothing);
    await tester.tap(find.text('1 Termin exportieren'));
    await tester.pumpAndSettle();
    expect(result!.absences.map((a) => a.id), ['neu']);
    expect(result!.notes, isFalse);

    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Krank'));
    await tester.tap(find.text('Auch vergangene'));
    await tester.tap(find.text('Notizen mitnehmen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3 Termine exportieren'));
    await tester.pumpAndSettle();
    expect(result!.absences.map((a) => a.id), ['alt', 'neu', 'krank']);
    expect(result!.notes, isTrue);
  });

  testWidgets('Menü bei den Abwesenheiten: Export und Sortierung, auch schmal',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    late AppState state;
    await tester.runAsync(() async {
      await initializeDateFormatting('de_DE');
      final repo = Repository();
      state = AppState(repo, await repo.load());
      final today = dayOf(DateTime.now());
      await state.upsertAbsence(
          absence('u', AbsenceType.vacation, today, today));
    });
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: state, child: const AnTaTimeApp()),
    );
    await tester.pump();
    await tester.tap(find.text('Abwesend').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Liste'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mehr'));
    await tester.pumpAndSettle();
    // Der Text im Menüeintrag nimmt selbst keine Klicks an, der Eintrag schon.
    await tester.tap(find.text('Älteste zuerst'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(state.absenceSort.name, 'oldest');

    await tester.tap(find.byTooltip('Jahresansicht'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mehr'));
    await tester.pumpAndSettle();
    expect(find.text('Älteste zuerst'), findsNothing);
    await tester.tap(find.text('Als Kalenderdatei exportieren'));
    await tester.pumpAndSettle();
    expect(find.text('1 Termin exportieren'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
}
