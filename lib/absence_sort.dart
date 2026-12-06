import 'models.dart';

/// Reihenfolge der Abwesenheiten in der Liste.
enum AbsenceSort {
  newest('Neueste zuerst'),
  oldest('Älteste zuerst'),
  type('Nach Art'),
  longest('Längste zuerst');

  const AbsenceSort(this.label);
  final String label;

  static AbsenceSort byName(Object? name) =>
      values.where((v) => v.name == name).firstOrNull ?? newest;
}

/// Sortiert [absences] nach [sort]; [workdays] liefert die Arbeitstage einer
/// Abwesenheit (für [AbsenceSort.longest]). Bei Gleichstand – und innerhalb
/// einer Art – steht die neuere Abwesenheit oben.
List<Absence> sortAbsences(
  Iterable<Absence> absences,
  AbsenceSort sort, {
  required double Function(Absence a) workdays,
}) {
  int newest(Absence a, Absence b) => b.from.compareTo(a.from);
  int or(int first, int Function() then) => first != 0 ? first : then();
  // Arbeitstage nur einmal je Abwesenheit berechnen.
  final days = sort == AbsenceSort.longest
      ? {for (final a in absences) a: workdays(a)}
      : const <Absence, double>{};
  return absences.toList()
    ..sort(switch (sort) {
      AbsenceSort.newest => newest,
      AbsenceSort.oldest => (a, b) => a.from.compareTo(b.from),
      AbsenceSort.type => (a, b) => or(
          a.type.index.compareTo(b.type.index),
          () => or(a.label.compareTo(b.label), () => newest(a, b))),
      AbsenceSort.longest => (a, b) =>
          or(days[b]!.compareTo(days[a]!), () => newest(a, b)),
    });
}
