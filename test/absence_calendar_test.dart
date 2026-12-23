import 'package:antatime/absence_calendar.dart';
import 'package:antatime/app_state.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/widgets/absence_calendar_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  Absence absence(String id, AbsenceType type, DateTime from, DateTime to,
          [String? note]) =>
      Absence(id: id, type: type, from: from, to: to, note: note);

  final vacation = absence('u1', AbsenceType.vacation, DateTime(2026, 12, 28),
      DateTime(2026, 12, 31), 'Ski');
  final sick = absence(
      'k1', AbsenceType.sick, DateTime(2026, 11, 2), DateTime(2026, 11, 2));

  group('Termine', () {
    final data = AppData(
      sessions: [],
      absences: [vacation, sick],
      closures: [
        absence('f1', AbsenceType.closure, DateTime(2026, 12, 23),
            DateTime(2027, 1, 5), 'Kita zu'),
      ],
      settings: Settings(),
    );

    test('ohne Krankheit, Ferien und Notizen, bis man sie wählt', () {
      expect(absenceCalendarEvents(data, AbsenceCalendarConfig()), [
        {
          'id': 'u1',
          'title': 'Urlaub',
          'start': '2026-12-28',
          'end': '2027-01-01',
          'note': null,
          'busy': true,
        },
      ]);
    });

    test('alles gewählt: nach Datum, Ferien mit Namen und nicht beschäftigt',
        () {
      final events = absenceCalendarEvents(
          data,
          AbsenceCalendarConfig(
              types: AbsenceType.selectable.toSet(), notes: true));
      expect([for (final e in events) e['title']],
          ['Krank', 'Kita zu', 'Urlaub']);
      expect([for (final e in events) e['busy']], [true, false, true]);
      expect([for (final e in events) e['note']], [null, null, 'Ski']);
    });

    test('Einstellung übersteht das Speichern', () {
      final config = AbsenceCalendarConfig.decode(
          AbsenceCalendarConfig(types: {AbsenceType.sick}, notes: true)
              .encode())!;
      expect(config.types, {AbsenceType.sick});
      expect(config.notes, isTrue);
      expect(AbsenceCalendarConfig.decode(null), isNull);
      expect(AbsenceCalendarConfig.decode('kaputt'), isNull);
    });
  });

  group('Abgleich', () {
    /// Was die native Seite bekam: Kennungen der Termine, `null` = entfernt.
    late List<List<Object?>?> applied;
    late bool permitted;
    late AppState state;

    setUp(() {
      applied = [];
      permitted = true;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final name in ['antatime/presence', 'antatime/notification']) {
        messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
          return call.method == 'takeNativeChanges' ? <String, int>{} : null;
        });
      }
      messenger.setMockMethodCallHandler(
          const MethodChannel('antatime/calendar'), (call) async {
        if (call.method == 'requestPermission') return permitted;
        if (!permitted) {
          throw PlatformException(
              code: 'calendar', message: 'Der Zugriff auf den Kalender fehlt');
        }
        applied.add((call.arguments as List?)
            ?.map((e) => (e as Map)['id'])
            .toList());
        return null;
      });
    });

    Future<void> open(WidgetTester tester) async {
      await tester.runAsync(() async {
        final repo = Repository();
        state = AppState(repo, await repo.load());
        await state.loadDeviceSettings();
      });
    }

    Future<void> pumpTile(WidgetTester tester) async {
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: AbsenceCalendarTile())),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    testWidgets('folgt jeder Änderung, aber nur bei echten Unterschieden',
        (tester) async {
      await open(tester);
      await tester.runAsync(() async {
        await state.upsertAbsence(vacation);
        expect(applied, isEmpty); // ausgeschaltet

        await state.setAbsenceCalendar(AbsenceCalendarConfig());
        expect(applied, [
          ['u1'],
        ]);
        await state.upsertAbsence(sick); // nicht gewählt
        await state.reload();
        expect(applied, hasLength(1));

        await state.deleteAbsence('u1');
        await pumpEventQueue();
        expect(applied.last, isEmpty);

        await state.setAbsenceCalendar(null);
        expect(applied, hasLength(3));
        expect(applied.last, isNull);
      });
    });

    testWidgets('nach einem Neustart wird einmal abgeglichen', (tester) async {
      await open(tester);
      await tester.runAsync(() async {
        await state.upsertAbsence(vacation);
        await state.setAbsenceCalendar(AbsenceCalendarConfig());
      });
      applied.clear();
      await open(tester);
      await settle(tester);
      expect(applied, [
        ['u1'],
      ]);
    });

    testWidgets('Zurücksetzen entfernt den Kalender', (tester) async {
      await open(tester);
      await tester.runAsync(() async {
        await state.setAbsenceCalendar(AbsenceCalendarConfig());
        await state.resetApp();
        await pumpEventQueue();
      });
      expect(state.absenceCalendar, isNull);
      expect(applied.last, isNull);
    });

    testWidgets('entzogener Zugriff steht in den Einstellungen und wird '
        'nachgeholt', (tester) async {
      await open(tester);
      await tester.runAsync(() async {
        await state.setAbsenceCalendar(AbsenceCalendarConfig());
        permitted = false;
        await state.upsertAbsence(vacation);
        await pumpEventQueue();
      });
      await pumpTile(tester);
      expect(find.text('Der Zugriff auf den Kalender fehlt'), findsOneWidget);
      permitted = true;
      await tester.runAsync(() async {
        await state.reload();
        await pumpEventQueue();
      });
      await tester.pumpAndSettle();
      expect(applied.last, ['u1']);
      expect(find.text('Der Zugriff auf den Kalender fehlt'), findsNothing);
    });

    testWidgets('Einschalten fragt nach den Arten', (tester) async {
      await open(tester);
      await pumpTile(tester);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('Im Kalender anzeigen'), findsOneWidget);
      expect(
          tester
              .widget<CheckboxListTile>(
                  find.widgetWithText(CheckboxListTile, 'Krank'))
              .value,
          isFalse);
      await tester.tap(find.text('Krank'));
      await tester.tap(find.text('OK'));
      await settle(tester);
      expect(state.absenceCalendar!.types, contains(AbsenceType.sick));
      expect(find.textContaining('Konten verwalten'), findsOneWidget);
      expect(applied, hasLength(1));
    });

    testWidgets('ohne Zugriff bleibt er aus', (tester) async {
      permitted = false;
      await open(tester);
      await pumpTile(tester);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await settle(tester);
      expect(state.absenceCalendar, isNull);
      expect(find.text('Der Zugriff auf den Kalender fehlt'), findsOneWidget);
    });
  });
}
