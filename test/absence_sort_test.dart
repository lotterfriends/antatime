import 'package:antatime/absence_sort.dart';
import 'package:antatime/models.dart';
import 'package:antatime/repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Absence _a(String id, AbsenceType type, int fromDay, int toDay) => Absence(
      id: id,
      type: type,
      from: DateTime(2026, 3, fromDay),
      to: DateTime(2026, 3, toDay),
    );

void main() {
  final vacation = _a('urlaub', AbsenceType.vacation, 2, 6);
  final sick = _a('krank', AbsenceType.sick, 10, 11);
  final other = _a('sonstiges', AbsenceType.other, 20, 20);
  final lateVacation = _a('urlaub2', AbsenceType.vacation, 23, 24);
  final all = [sick, lateVacation, vacation, other];

  double days(Absence a) => a.to.difference(a.from).inDays + 1;
  List<String> ids(AbsenceSort sort) =>
      [for (final a in sortAbsences(all, sort, workdays: days)) a.id];

  test('Neueste zuerst', () {
    expect(ids(AbsenceSort.newest), ['urlaub2', 'sonstiges', 'krank', 'urlaub']);
  });

  test('Älteste zuerst', () {
    expect(ids(AbsenceSort.oldest), ['urlaub', 'krank', 'sonstiges', 'urlaub2']);
  });

  test('Nach Art: gleiche Art zusammen, darin die neuere oben', () {
    final sorted = ids(AbsenceSort.type);
    expect(sorted.indexOf('urlaub2') + 1, sorted.indexOf('urlaub'));
    expect(sorted.toSet(), {'urlaub', 'urlaub2', 'krank', 'sonstiges'});
  });

  test('Längste zuerst, bei gleicher Dauer die neuere oben', () {
    expect(ids(AbsenceSort.longest), ['urlaub', 'urlaub2', 'krank', 'sonstiges']);
  });

  test('Die übergebene Liste bleibt unverändert', () {
    sortAbsences(all, AbsenceSort.oldest, workdays: days);
    expect(all.first, sick);
  });

  test('Die Auswahl wird gespeichert; Unbekanntes gilt als „Neueste zuerst“', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final repo = Repository();
    expect(await repo.loadAbsenceSort(), AbsenceSort.newest);
    await repo.saveAbsenceSort(AbsenceSort.longest);
    expect(await Repository().loadAbsenceSort(), AbsenceSort.longest);
    expect(AbsenceSort.byName('gibt es nicht'), AbsenceSort.newest);
  });

  test('Die Ansicht wird gespeichert; ohne Auswahl die Jahresansicht', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final repo = Repository();
    expect(await repo.loadAbsenceYearView(), isTrue);
    await repo.saveAbsenceYearView(false);
    expect(await Repository().loadAbsenceYearView(), isFalse);
    await repo.saveAbsenceYearView(true);
    expect(await Repository().loadAbsenceYearView(), isTrue);
  });
}
