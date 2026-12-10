import 'package:antatime/app_state.dart';
import 'package:antatime/balance.dart';
import 'package:antatime/bulk_entry.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de_DE'));
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  // Montag, 2. bis Sonntag, 8. November 2026.
  DateTime day(int d) => DateTime(2026, 11, d);
  const times = BulkTimes(
      from: 8 * 60, to: 16 * 60 + 30, breakFrom: 12 * 60, breakTo: 12 * 60 + 30);

  AppData data() => AppData(
        sessions: [
          WorkSession(
              id: 'mi',
              start: DateTime(2026, 11, 4, 9),
              end: DateTime(2026, 11, 4, 12)),
        ],
        absences: [
          Absence(
              id: 'u', type: AbsenceType.vacation, from: day(5), to: day(5)),
        ],
        settings: Settings(startDate: DateTime(2026, 1, 1)),
      );

  test('Zeiten prüfen', () {
    expect(times.validate(), isNull);
    expect(times.worked, const Duration(hours: 8));
    expect(const BulkTimes(from: 480, to: 480).validate(), contains('Ende'));
    expect(
        const BulkTimes(from: 480, to: 960, breakFrom: 480, breakTo: 510)
            .validate(),
        contains('innerhalb'));
    expect(
        const BulkTimes(from: 480, to: 960, breakFrom: 720, breakTo: 720)
            .validate(),
        contains('Pause'));
    expect(const BulkTimes(from: 480, to: 960).worked,
        const Duration(hours: 8));
  });

  test('Nur Tage ohne Erfassung, ohne freie Tage und Abwesenheiten', () {
    final calc = BalanceCalculator(data(), DateTime(2026, 11, 20, 12));
    var n = 0;
    final plan =
        planBulkEntry(calc, day(2), day(8), times, id: () => 'n${n++}');
    expect(plan.days, [day(2), day(3), day(6)]);
    expect(plan.skipped.map((s) => s.$1.day), [4, 5, 7, 8]);
    expect(plan.skipped.first.$2, 'schon erfasst');
    expect(summarizeSkipped(plan.skipped), contains('2 frei'));
    // Mit Pause zwei Arbeitszeiten je Tag.
    expect(plan.sessions, hasLength(6));
    expect(plan.sessions[0].start, DateTime(2026, 11, 2, 8));
    expect(plan.sessions[0].end, DateTime(2026, 11, 2, 12));
    expect(plan.sessions[1].start, DateTime(2026, 11, 2, 12, 30));
    expect(plan.sessions[1].end, DateTime(2026, 11, 2, 16, 30));

    // Auch freie Tage und Abwesenheiten – nur der erfasste Tag bleibt aus.
    final all = planBulkEntry(calc, day(2), day(8),
        const BulkTimes(from: 480, to: 960),
        onlyWorkdays: false);
    expect(all.days, hasLength(6));
    expect(all.sessions, hasLength(6));
    expect(all.skipped.single.$1, day(4));
  });

  test('Zeitraum: höchstens $maxBulkDays Tage, nicht vor Erfassungsbeginn',
      () {
    expect(validateBulkRange(day(2), day(8)), isNull);
    expect(validateBulkRange(DateTime(2026, 1, 1), DateTime(2026, 4, 2)),
        isNull);
    expect(validateBulkRange(DateTime(2026, 1, 1), DateTime(2026, 4, 3)),
        contains('höchstens'));
    expect(validateBulkRange(day(8), day(2)), contains('vor dem Beginn'));

    final d = data()..settings.startDate = day(4);
    final calc = BalanceCalculator(d, DateTime(2026, 11, 20, 12));
    final plan = planBulkEntry(calc, day(2), day(6), times);
    expect(plan.days, [day(6)]);
    expect(plan.skipped.take(2).map((s) => s.$2),
        everyElement('vor Erfassungsbeginn'));
    // Ohne „Nur Arbeitstage“ zählt der Erfassungsbeginn nicht.
    expect(
        planBulkEntry(calc, day(2), day(6), times, onlyWorkdays: false).days,
        [day(2), day(3), day(5), day(6)]);
  });

  test('Über Mitternacht hineinragende Arbeitszeit und Zukunft', () {
    final d = data()
      ..sessions.add(WorkSession(
          id: 'nacht',
          start: DateTime(2026, 11, 2, 22),
          end: DateTime(2026, 11, 3, 1)));
    // Freitag, 12 Uhr: Der Freitag wäre noch nicht zu Ende.
    final calc = BalanceCalculator(d, DateTime(2026, 11, 6, 12));
    final plan = planBulkEntry(calc, day(2), day(6), times);
    expect(plan.days, isEmpty);
    expect(plan.skipped.last, (day(6), 'liegt in der Zukunft'));
    expect(plan.skipped[1], (day(3), 'schon erfasst'));
  });

  test('App: speichert alle Tage oder keinen', () async {
    final repo = Repository();
    final state = AppState(repo, await repo.load());
    addTearDown(state.dispose);
    await state.importData(data());

    // Der Dialog zeigte andere Tage (gleich viele): nichts speichern.
    expect(
        await state.addBulk(day(2), day(8), times,
            onlyWorkdays: true, expected: [day(2), day(3), day(4)]),
        contains('inzwischen geändert'));
    expect(state.data.sessions, hasLength(1));

    expect(
        await state.addBulk(day(2), day(8), times,
            onlyWorkdays: true, expected: [day(2), day(3), day(6)]),
        isNull);
    expect(state.data.sessions, hasLength(7));
    expect((await repo.load()).sessions, hasLength(7));
    // Ein zweites Mal gibt es nichts mehr zu erfassen.
    expect(
        await state.addBulk(day(2), day(8), times,
            onlyWorkdays: true, expected: const []),
        contains('keinen Tag'));
  });
}
