import 'dart:convert';

import 'package:antatime/app_state.dart';
import 'package:antatime/balance.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:antatime/sync/sync_records.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Absence _closure(String id, int from, int to, {String? name}) => Absence(
      id: id,
      type: AbsenceType.closure,
      from: DateTime(2026, 3, from),
      to: DateTime(2026, 3, to),
      note: name,
    );

Absence _vacation(String id, int from, int to) => Absence(
      id: id,
      type: AbsenceType.vacation,
      from: DateTime(2026, 3, from),
      to: DateTime(2026, 3, to),
    );

AppData _data({List<Absence>? absences, List<Absence>? closures}) => AppData(
      sessions: [],
      absences: absences ?? [],
      closures: closures,
      settings: Settings(startDate: DateTime(2026, 3, 1)),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Montag, 2. März 2026 bis Freitag, 6. März 2026.
  final now = DateTime(2026, 3, 9, 8);

  test('Ferien/Schließzeit hat keine Wirkung auf das Stundenkonto', () {
    final plain = BalanceCalculator(_data(), now);
    final marked = BalanceCalculator(
        _data(closures: [_closure('f', 2, 6, name: 'Kita zu')]), now);
    expect(marked.balance(), plain.balance());
    expect(marked.absenceFor(DateTime(2026, 3, 3)), isNull);
    expect(marked.statsFor(DateTime(2026, 3, 3)).absence, isNull);
    expect(marked.closuresFor(DateTime(2026, 3, 3)).single.label, 'Kita zu');
    expect(marked.closuresFor(DateTime(2026, 3, 7)), isEmpty);
    // Zum Vergleich: Urlaub im selben Zeitraum wirkt sehr wohl.
    final vacation =
        BalanceCalculator(_data(absences: [_vacation('u', 2, 6)]), now);
    expect(vacation.balance(), isNot(plain.balance()));
  });

  test('Name steht in der Notiz; ohne Namen gilt die Art', () {
    expect(_closure('f', 2, 6, name: 'Osterferien').label, 'Osterferien');
    expect(_closure('f', 2, 6).label, 'Ferien / Schließzeit');
    expect(AbsenceType.editable, isNot(contains(AbsenceType.closure)));
    expect(AbsenceType.selectable, contains(AbsenceType.closure));
  });

  test('Sync: eigene Datensatzart „f:“, getrennt von Abwesenheiten', () {
    final data = _data(
        absences: [_vacation('u', 2, 3)],
        closures: [_closure('f', 2, 6, name: 'Osterferien')]);
    final records = recordsOf(data);
    expect(records.keys, containsAll(['a:u', 'f:f']));
    expect(records.keys, isNot(contains('a:f')));
    expect(contentOf(data, 'f:f'), records['f:f']);

    final other = _data();
    applyRecord(other, 'f:f', jsonDecode(records['f:f']!));
    expect(other.absences, isEmpty);
    expect(other.closures.single.label, 'Osterferien');
    expect(other.closures.single.isClosure, isTrue);

    applyRecord(other, 'f:f', null, deleted: true);
    expect(other.closures, isEmpty);

    // Eine Abwesenheit unter „f:“ wird abgelehnt, bevor sich etwas ändert.
    expect(() => applyRecord(other, 'f:u', jsonDecode(records['a:u']!)),
        throwsFormatException);
    expect(other.closures, isEmpty);
  });

  test('Export und Import behalten Ferien/Schließzeiten', () {
    final data = _data(
        absences: [_vacation('u', 2, 3)],
        closures: [_closure('f', 2, 6, name: 'Osterferien')]);
    final imported = Repository.importJson(Repository.exportJson(data));
    expect(imported.absences.single.id, 'u');
    expect(imported.closures.single.label, 'Osterferien');
    expect(imported.closures.single.isClosure, isTrue);
    // Ohne Ferien bleibt der Export wie bisher.
    expect(Repository.exportJson(_data()), isNot(contains('closures')));
  });

  group('Eintragen', () {
    late AppState state;
    late Repository repo;

    setUp(() async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
          const MethodChannel('antatime/presence'), (call) async => null);
      messenger.setMockMethodCallHandler(
          const MethodChannel('antatime/notification'),
          (call) async =>
              call.method == 'takeNativeChanges' ? <String, int>{} : null);
      repo = Repository();
      state = AppState(repo, await repo.load());
    });

    tearDown(() => state.dispose());

    test('Ferien verdrängen keinen Urlaub und überschneiden sich', () async {
      await state.upsertAbsence(_vacation('u', 2, 6));
      await state.upsertAbsence(_closure('f1', 1, 10, name: 'Schulferien'));
      await state.upsertAbsence(_closure('f2', 4, 5, name: 'Kita zu'));
      expect(state.data.absences.single.id, 'u');
      expect(state.data.absences.single.to, DateTime(2026, 3, 6));
      expect(state.data.closures.map((a) => a.id), unorderedEquals(['f1', 'f2']));

      // Urlaub mitten in den Ferien lässt die Ferien unberührt.
      await state.upsertAbsence(_vacation('u2', 9, 9));
      expect(state.data.closures.length, 2);

      // Gespeichert und wieder geladen.
      final loaded = await Repository().load();
      expect(loaded.closures.length, 2);
      expect(loaded.absences.length, 2);
    });

    test('Art ändern verschiebt den Eintrag, Löschen entfernt ihn', () async {
      await state.upsertAbsence(_vacation('x', 2, 3));
      await state.upsertAbsence(_closure('x', 2, 3));
      expect(state.data.absences, isEmpty);
      expect(state.data.closures.single.id, 'x');

      await state.upsertAbsence(_vacation('x', 2, 3));
      expect(state.data.closures, isEmpty);
      expect(state.data.absences.single.id, 'x');

      await state.upsertAbsence(_closure('y', 2, 3));
      await state.deleteAbsence('y');
      expect(state.data.closures, isEmpty);
      expect((await Repository().load()).closures, isEmpty);
      expect(state.data.absences.single.id, 'x');
    });
  });
}
