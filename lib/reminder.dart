import 'balance.dart';
import 'labour_law.dart';
import 'models.dart';

/// Wurde die Zeiterfassung an [day] schon gestartet (oder läuft sie noch)?
bool startedOn(AppData data, DateTime day) {
  final d = dayOf(day);
  for (final s in data.sessions) {
    if (s.isRunning || dayOf(s.start) == d) return true;
  }
  return false;
}

/// Nächste Zeitpunkte, zu denen an den Start der Zeiterfassung erinnert
/// wird: an Arbeitstagen ohne Feiertag/Abwesenheit um
/// [Settings.reminderMinutes], heute nur, falls noch nicht gestartet.
///
/// Betrachtet die nächsten [days] Tage ab heute (iOS erlaubt höchstens 64
/// geplante Benachrichtigungen; beim nächsten Öffnen der App wird neu
/// geplant).
List<DateTime> reminderTimes(AppData data, DateTime now, {int days = 30}) {
  final minutes = data.settings.reminderMinutes;
  if (minutes == null) return const [];
  final calc = BalanceCalculator(data, now);
  final today = dayOf(now);
  final result = <DateTime>[];
  for (var i = 0; i < days; i++) {
    final day = DateTime(today.year, today.month, today.day + i);
    final at = DateTime(day.year, day.month, day.day, minutes ~/ 60,
        minutes % 60);
    if (!at.isAfter(now)) continue;
    if (!_remindOn(calc, day)) continue;
    if (i == 0 && startedOn(data, day)) continue;
    result.add(at);
  }
  return result;
}

/// Ist [day] ein Arbeitstag ab Erfassungsbeginn ohne Feiertag/Abwesenheit?
bool isWorkday(AppData data, DateTime day) =>
    _remindOn(BalanceCalculator(data, day), dayOf(day));

/// Arbeitstag ab Erfassungsbeginn ohne Feiertag/Abwesenheit?
bool _remindOn(BalanceCalculator calc, DateTime day) =>
    calc.settingsFor(day).workdays.contains(day.weekday) &&
    !day.isBefore(calc.settings.startDate) &&
    calc.absenceFor(day) == null;

/// Zeiträume der nächsten [days] Tage ab heute, in denen die
/// Steuer-Benachrichtigung (Start/Pause) auch ohne laufende Arbeitszeit
/// angezeigt wird: an Arbeitstagen ohne Feiertag/Abwesenheit von
/// [Settings.notificationFrom] bis [Settings.notificationUntil].
///
/// Für Android: Die native Seite blendet die Benachrichtigung damit selbst
/// ein und aus, auch bei geschlossener App (TrackingNotification.kt).
List<(DateTime, DateTime)> notificationWindows(AppData data, DateTime now,
    {int days = 30}) {
  final s = data.settings;
  if (s.notificationUntil <= s.notificationFrom) return const [];
  final calc = BalanceCalculator(data, now);
  final today = dayOf(now);
  final result = <(DateTime, DateTime)>[];
  for (var i = 0; i < days; i++) {
    final day = DateTime(today.year, today.month, today.day + i);
    if (!_remindOn(calc, day)) continue;
    result.add((
      DateTime(day.year, day.month, day.day, 0, s.notificationFrom),
      DateTime(day.year, day.month, day.day, 0, s.notificationUntil),
    ));
  }
  return result;
}

/// Wird die Steuer-Benachrichtigung jetzt angezeigt (sofern eingeschaltet)?
/// Immer, solange die Arbeitszeit läuft – sonst nur an Arbeitstagen im
/// eingestellten Zeitraum (siehe [notificationWindows]).
bool trackingNotificationVisible(AppData data, DateTime now) =>
    data.running != null ||
    notificationWindows(data, now, days: 1)
        .any((w) => !now.isBefore(w.$1) && now.isBefore(w.$2));

/// Soll-Zeiten der nächsten [days] Tage ab heute, an denen beim Erreichen
/// der Tagesstunden benachrichtigt wird (leer, wenn ausgeschaltet).
///
/// Für Android: Die native Seite plant damit selbst, auch wenn die
/// Arbeitszeit über die Benachrichtigung bei geschlossener App gestartet
/// wird.
Map<DateTime, Duration> targetReminderDays(AppData data, DateTime now,
    {int days = 30}) {
  if (!data.settings.targetReminder) return const {};
  final calc = BalanceCalculator(data, now);
  final today = dayOf(now);
  final result = <DateTime, Duration>{};
  for (var i = 0; i < days; i++) {
    final day = DateTime(today.year, today.month, today.day + i);
    if (_remindOn(calc, day)) result[day] = calc.targetFor(day);
  }
  return result;
}

/// Zeitpunkt, zu dem heute die Tagesstunden erreicht sind, wenn die
/// laufende Arbeitszeit weiterläuft – `null`, wenn ausgeschaltet, keine
/// Arbeitszeit läuft, heute kein Arbeitstag ist oder das Soll schon
/// erreicht ist.
DateTime? targetReachedAt(AppData data, DateTime now) {
  if (!data.settings.targetReminder || data.running == null) return null;
  final calc = BalanceCalculator(data, now);
  if (!_remindOn(calc, dayOf(now))) return null;
  final stats = calc.statsFor(now);
  if (stats.target <= Duration.zero || stats.worked >= stats.target) {
    return null;
  }
  // Mit Pausenabzug wächst die Arbeitszeit nicht gleichmäßig weiter.
  if (calc.settingsFor(now).deductsLegalBreaks) {
    final gross = grossForNet(stats.target, stats.legalBreaks);
    return now.add(gross - stats.grossWorked);
  }
  return now.add(stats.target - stats.worked);
}

/// Montag der Woche von [day].
DateTime weekStartOf(DateTime day) =>
    DateTime(day.year, day.month, day.day - (day.weekday - 1));

/// Soll der Woche (Montag bis Sonntag) ab [weekStart] für die Erinnerung an
/// die Wochenstunden: Summe der Tages-Soll-Zeiten ohne Feiertage,
/// Abwesenheiten und Tage vor dem Erfassungsbeginn.
Duration weekTarget(BalanceCalculator calc, DateTime weekStart) {
  var total = Duration.zero;
  for (var i = 0; i < 7; i++) {
    final day = DateTime(weekStart.year, weekStart.month, weekStart.day + i);
    if (day.isBefore(calc.settings.startDate)) continue;
    if (calc.absenceFor(day) != null) continue;
    total += calc.targetFor(day);
  }
  return total;
}

/// Soll-Zeiten der nächsten [weeks] Wochen ab der laufenden (Schlüssel:
/// Montag), in denen beim Erreichen der Wochenstunden benachrichtigt wird
/// (leer, wenn ausgeschaltet; Wochen ohne Soll fehlen).
///
/// Für Android, wie [targetReminderDays] (WeekTargetReminder.kt).
Map<DateTime, Duration> weekTargetReminderWeeks(AppData data, DateTime now,
    {int weeks = 5}) {
  if (!data.settings.weekTargetReminder) return const {};
  final calc = BalanceCalculator(data, now);
  final first = weekStartOf(now);
  final result = <DateTime, Duration>{};
  for (var i = 0; i < weeks; i++) {
    final start = DateTime(first.year, first.month, first.day + 7 * i);
    final target = weekTarget(calc, start);
    if (target > Duration.zero) result[start] = target;
  }
  return result;
}

/// Zeitpunkt, zu dem in dieser Woche die Wochenstunden ([weekTarget])
/// erreicht sind, wenn die laufende Arbeitszeit weiterläuft – `null`, wenn
/// ausgeschaltet, keine Arbeitszeit läuft, die Woche kein Soll hat, es schon
/// erreicht ist oder erst nach Ende der Woche erreicht würde.
///
/// Anders als bei den Tagesstunden zählt jede Arbeitszeit der Woche, auch am
/// Wochenende oder an einem Feiertag.
DateTime? weekTargetReachedAt(AppData data, DateTime now) {
  if (!data.settings.weekTargetReminder || data.running == null) return null;
  final calc = BalanceCalculator(data, now);
  final start = weekStartOf(now);
  final end = DateTime(start.year, start.month, start.day + 7);
  final target = weekTarget(calc, start);
  var worked = Duration.zero;
  for (var i = 0; i < 7; i++) {
    worked += calc
        .statsFor(DateTime(start.year, start.month, start.day + i))
        .worked;
  }
  if (target <= Duration.zero || worked >= target) return null;
  var remaining = target - worked;
  // Mit Pausenabzug wächst die Arbeitszeit von heute nicht gleichmäßig
  // weiter (siehe [targetReachedAt]).
  if (calc.settingsFor(now).deductsLegalBreaks) {
    final today = calc.statsFor(now);
    remaining =
        grossForNet(today.worked + remaining, today.legalBreaks) -
            today.grossWorked;
  }
  final at = now.add(remaining);
  return at.isBefore(end) ? at : null;
}

/// Werden Tages- und Wochenstunden zur selben Zeit erreicht ([day] aus
/// [targetReachedAt], [week] aus [weekTargetReachedAt], höchstens eine Minute
/// auseinander)? Dann gibt es statt zweier Benachrichtigungen eine
/// gemeinsame. Die Android-Seite rechnet genauso (WeekTargetReminder.kt).
bool targetsCoincide(DateTime? day, DateTime? week) =>
    day != null &&
    week != null &&
    day.difference(week).abs() < const Duration(minutes: 1);

/// Zeitpunkt, zu dem an das Ende der Pause erinnert wird (siehe
/// [Settings.breakReminder]) – `null`, wenn ausgeschaltet, gerade eine
/// Arbeitszeit läuft, heute „Feierabend“ gewählt wurde ([stoppedToday]) oder
/// die Pause nicht im eingestellten Zeitraum begann.
///
/// Die Pause beginnt mit dem Ende der letzten Arbeitszeit von heute; maßgeblich
/// ist die Minute (13:00:30 liegt also noch in 12:00–13:00). Pausen der
/// automatischen Pause zählen nicht, sie wird von selbst fortgesetzt.
///
/// Der Zeitpunkt kann schon vorbei sein; ob dann noch benachrichtigt wird,
/// entscheidet der Aufrufer. Die Android-Seite rechnet genauso
/// (BreakReminder.kt).
DateTime? breakReminderAt(AppData data, DateTime now,
    {bool stoppedToday = false}) {
  final s = data.settings;
  if (!s.breakReminder ||
      s.breakReminderLength <= 0 ||
      stoppedToday ||
      data.running != null) {
    return null;
  }
  final today = dayOf(now);
  DateTime? pause;
  for (final x in data.sessions) {
    final end = x.end;
    if (end == null || dayOf(end) != today) continue;
    if (pause == null || end.isAfter(pause)) pause = end;
  }
  if (pause == null) return null;
  final minute = pause.hour * 60 + pause.minute;
  if (minute < s.breakReminderFrom || minute > s.breakReminderUntil) {
    return null;
  }
  if (s.autoBreak && minute == s.autoBreakMinutes && pause.second == 0) {
    return null;
  }
  return pause.add(Duration(minutes: s.breakReminderLength));
}
