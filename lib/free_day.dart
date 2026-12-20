import 'balance.dart';
import 'models.dart';

/// Freier Tag für die Widgets auf dem Startbildschirm: Statt Arbeitszeit
/// und Start-Knopf zeigen sie dann ein Bild ([kind]), was für ein Tag es
/// ist ([label]) und einen Gruß ([wish]) – solange an dem Tag nichts
/// erfasst ist und keine Arbeitszeit läuft (das prüfen die Widgets selbst).
class FreeDay {
  const FreeDay(this.kind, this.label, this.wish);

  /// Art des Tags, bestimmt das Bild: `weekend`, `holiday`, `vacation`,
  /// `sick`, `overtime` oder `other` (Android: `ic_widget_free_<kind>`,
  /// iOS: `FreeDayView` in ios/AnTaTimeWidget).
  final String kind;

  /// „Wochenende“, „Freier Tag“, der Name des Feiertags oder die Art der
  /// Abwesenheit („Urlaub“, „Krank“ …).
  final String label;

  /// Kurzer Gruß darunter, z. B. „Schönen Urlaub!“.
  final String wish;

  Map<String, String> toJson() => {'kind': kind, 'label': label, 'wish': wish};

  @override
  bool operator ==(Object other) =>
      other is FreeDay &&
      other.kind == kind &&
      other.label == label &&
      other.wish == wish;

  @override
  int get hashCode => Object.hash(kind, label, wish);

  @override
  String toString() => 'FreeDay($kind, $label, $wish)';
}

/// Ist [day] frei – ein ganzer Feiertag, eine Abwesenheit (Urlaub, krank,
/// Überstundenabbau …) oder kein Arbeitstag laut Einstellungen? Sonst
/// `null`. Halbe Feiertage (Heiligabend/Silvester) und Ferien/Schließzeiten
/// zählen nicht als frei.
FreeDay? freeDayOn(BalanceCalculator calc, DateTime day) {
  final absence = calc.absenceFor(day);
  if (absence != null) {
    return switch (absence.type) {
      AbsenceType.holiday => FreeDay(
        'holiday',
        absence.label,
        'Schönen Feiertag!',
      ),
      AbsenceType.vacation => FreeDay(
        'vacation',
        absence.label,
        'Schönen Urlaub!',
      ),
      AbsenceType.sick => FreeDay('sick', absence.label, 'Gute Besserung!'),
      AbsenceType.overtime => FreeDay(
        'overtime',
        absence.label,
        'Genieß den freien Tag!',
      ),
      _ => FreeDay('other', absence.label, 'Heute frei'),
    };
  }
  if (calc.settingsFor(day).workdays.contains(day.weekday)) return null;
  return day.weekday >= DateTime.saturday
      ? const FreeDay('weekend', 'Wochenende', 'Schönes Wochenende!')
      : const FreeDay('weekend', 'Freier Tag', 'Genieß den freien Tag!');
}

/// Freie Tage ab heute für die nächsten [days] Tage, nach Tag
/// (`yyyy-MM-dd`, siehe [dayKey]). Die Widgets brauchen sie im Voraus,
/// damit sie um Mitternacht ohne die App umschalten können.
Map<String, Map<String, String>> freeDaysAhead(
  AppData data,
  DateTime now, {
  int days = 30,
}) {
  final calc = BalanceCalculator(data, now);
  final today = dayOf(now);
  return {
    for (var i = 0; i < days; i++)
      if (freeDayOn(calc, DateTime(today.year, today.month, today.day + i))
          case final free?)
        dayKey(DateTime(today.year, today.month, today.day + i)): free.toJson(),
  };
}
