/// Schulferien in Deutschland je Bundesland.
///
/// Anders als die gesetzlichen Feiertage (`holidays.dart`) lassen sich
/// Schulferien nicht berechnen: Die Länder legen sie Jahr für Jahr fest.
/// Sie stehen deshalb als Tabelle in `school_holidays_data.dart`, erzeugt
/// von `scripts/generate_school_holidays.py`; für neue Schuljahre das Skript
/// erneut laufen lassen. Bewegliche Ferientage einzelner Schulen sind nicht
/// enthalten und können als „Ferien / Schließzeit“ eingetragen werden.
library;

import 'holidays.dart';
import 'school_holidays_data.dart';

class SchoolHoliday {
  const SchoolHoliday(this.from, this.to, this.name);
  final DateTime from;
  final DateTime to;
  final String name;
}

/// Kennung berechneter Schulferien (`Absence.id`) – im Unterschied zu von
/// Hand eingetragenen Ferien und Schließzeiten nicht zu bearbeiten.
const schoolHolidayIdPrefix = 'school-';

DateTime _date(int yyyymmdd) =>
    DateTime(yyyymmdd ~/ 10000, yyyymmdd ~/ 100 % 100, yyyymmdd % 100);

/// Schulferien im Bundesland [state], nach Beginn sortiert (`null` = keine).
List<SchoolHoliday> schoolHolidaysFor(FederalState? state) => [
      for (final (from, to, name)
          in schoolHolidayData[state?.name] ?? const <(int, int, String)>[])
        SchoolHoliday(_date(from), _date(to), name),
    ];

/// Letztes Jahr, für das die Tabelle Ferien des Bundeslands [state] kennt.
int? schoolHolidaysKnownUntil(FederalState state) {
  final rows = schoolHolidayData[state.name];
  if (rows == null || rows.isEmpty) return null;
  return rows.map((r) => r.$2).reduce((a, b) => a > b ? a : b) ~/ 10000;
}
