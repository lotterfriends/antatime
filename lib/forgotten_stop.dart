import 'balance.dart';
import 'format.dart';
import 'labour_law.dart';
import 'models.dart';

/// Kürzere Unterbrechungen gehören noch zum selben Arbeitsblock; ab dieser
/// Länge zählt die Zeit neu (Feierabend). Wie in ForgottenReminder.kt.
const forgottenBlockGap = Duration(hours: 4);

/// So lange wird nach „Läuft noch“ nicht erneut gefragt.
const forgottenSnooze = Duration(hours: 2);

/// So lange läuft ein Abschnitt mindestens, bevor gefragt wird: Wer gerade
/// erst (wieder) gestartet hat, hat nichts vergessen. Wie in
/// ForgottenReminder.kt.
const forgottenMinRunning = Duration(hours: 1);

/// Die laufende Arbeitszeit mit allem, was davor ohne längere Unterbrechung
/// ([forgottenBlockGap]) gearbeitet wurde – auch über Mitternacht. Daran
/// misst sich, ob das Ausstempeln womöglich vergessen wurde.
class ForgottenStop {
  const ForgottenStop({
    required this.running,
    required this.since,
    required this.askAt,
    required this.suggestion,
  });

  final WorkSession running;

  /// Beginn der ersten Arbeitszeit des Blocks.
  final DateTime since;

  /// Ab wann gefragt wird.
  final DateTime askAt;

  /// Vorgeschlagenes Ende: der Zeitpunkt, zu dem die Tagesstunden erreicht
  /// waren. `null`, wenn der nicht in die laufende Arbeitszeit fällt (z. B.
  /// abends noch einmal gestartet).
  final DateTime? suggestion;

  bool dueAt(DateTime now) => !now.isBefore(askAt);
}

/// Prüft die laufende Arbeitszeit (`null`: ausgeschaltet oder es läuft
/// keine). Ob schon gefragt wird, sagt [ForgottenStop.dueAt]. Vor
/// [snoozedUntil] wird nicht gefragt.
ForgottenStop? forgottenStop(BalanceCalculator calc,
    {DateTime? snoozedUntil}) {
  final data = calc.data;
  final running = data.running;
  if (!data.settings.forgottenReminder || running == null) return null;

  // Vom laufenden Abschnitt aus rückwärts.
  final before = data.sessions
      .where((s) => s.end != null && !s.end!.isAfter(running.start))
      .toList()
    ..sort((a, b) => b.end!.compareTo(a.end!));
  final block = [running];
  for (final s in before) {
    if (block.first.start.difference(s.end!) >= forgottenBlockGap) break;
    block.insert(0, s);
  }
  final since = block.first.start;
  final worked = block
      .where((s) => s.end != null)
      .fold(Duration.zero, (sum, s) => sum + s.end!.difference(s.start));

  final left = forgottenThreshold(calc, since) - worked;
  var askAt = running.start
      .add(left > forgottenMinRunning ? left : forgottenMinRunning);
  if (snoozedUntil != null && snoozedUntil.isAfter(askAt)) {
    askAt = snoozedUntil;
  }

  final target = _targetOn(calc, since);
  final gross = calc.settingsFor(since).deductsLegalBreaks
      ? grossForNet(target, legalBreaksOf(block))
      : target;
  final reached = running.start.add(gross - worked);
  // Auf die Minute, wie bei Eingaben von Hand.
  final end = DateTime(reached.year, reached.month, reached.day, reached.hour,
      reached.minute);
  return ForgottenStop(
    running: running,
    since: since,
    askAt: askAt,
    suggestion:
        end.isAfter(running.start) && end.isBefore(calc.now) ? end : null,
  );
}

/// Ab so viel Arbeitszeit am Stück wird bei einem Beginn am [day] gefragt:
/// nach der eingestellten Zeit, aber frühestens eine Stunde nach den
/// Tagesstunden (bei langen Arbeitstagen).
Duration forgottenThreshold(BalanceCalculator calc, DateTime day) {
  final set = Duration(minutes: calc.settings.forgottenReminderMinutes);
  final least = _targetOn(calc, day) + const Duration(hours: 1);
  return set > least ? set : least;
}

/// Tagesstunden am [day]; an freien Tagen die üblichen.
Duration _targetOn(BalanceCalculator calc, DateTime day) {
  final target = calc.targetFor(dayOf(day));
  return target > Duration.zero
      ? target
      : Duration(minutes: calc.settingsFor(dayOf(day)).dailyTargetMinutes);
}

/// [forgottenThreshold] je Tag, an dem ein Arbeitsblock begonnen haben oder
/// beginnen kann (leer, wenn ausgeschaltet).
///
/// Für Android: Die native Seite plant damit selbst, auch wenn die
/// Arbeitszeit bei geschlossener App gestartet wird (ForgottenReminder.kt).
Map<DateTime, Duration> forgottenReminderDays(AppData data, DateTime now,
    {int days = 30}) {
  if (!data.settings.forgottenReminder) return const {};
  final calc = BalanceCalculator(data, now);
  // Der laufende Block kann beliebig lange her sein (übers Wochenende
  // vergessen).
  final since = forgottenStop(calc)?.since;
  return {
    for (final day in [
      if (since != null) dayOf(since),
      for (var i = -2; i < days; i++)
        DateTime(now.year, now.month, now.day + i),
    ])
      day: forgottenThreshold(calc, day),
  };
}

/// Der erste Zeitpunkt nach [start] mit der Uhrzeit [hour]:[minute] – für
/// ein von Hand gewähltes Ende, auch nach Mitternacht.
DateTime firstTimeAfter(DateTime start, int hour, int minute) {
  final same = DateTime(start.year, start.month, start.day, hour, minute);
  return same.isAfter(start)
      ? same
      : DateTime(start.year, start.month, start.day + 1, hour, minute);
}

/// Text der Benachrichtigung (wie in ForgottenReminder.kt).
const forgottenTitle = 'Feierabend vergessen?';
String forgottenBody(DateTime since) =>
    'Die Arbeitszeit von ${formatTime(since)} Uhr läuft noch – tippen, um '
    'eine Endzeit zu übernehmen.';
