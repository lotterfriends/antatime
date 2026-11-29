import 'dart:convert';

import 'package:antatime/balance.dart';
import 'package:antatime/models.dart';
import 'package:antatime/reminder.dart';
import 'package:antatime/sync/sync_records.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Mo 9.11.2026, 10:00
  final at10 = DateTime(2026, 11, 9, 10);

  Settings manual() => Settings(
        startDate: DateTime(2026, 1, 1),
        manualDailyHours: true,
        dailyMinutes: {1: 9 * 60, 2: 9 * 60, 3: 8 * 60, 4: 8 * 60, 5: 6 * 60},
      );

  test('Standard aus: alle Arbeitstage mit den Tagesstunden', () {
    final s = Settings(dailyMinutes: {1: 9 * 60});
    expect(s.manualDailyHours, isFalse);
    expect(s.targetMinutesOn(1), 8 * 60);
    expect(s.dailyMinutesMismatch, isFalse);
    expect(Settings.fromJson(<String, dynamic>{}).manualDailyHours, isFalse);
  });

  test('Soll je Wochentag, fehlende Tage mit den Tagesstunden', () {
    final s = manual()..dailyMinutes.remove(4);
    final calc = BalanceCalculator(
        AppData(sessions: [], absences: [], settings: s), at10);
    expect(calc.targetFor(DateTime(2026, 11, 9)), const Duration(hours: 9));
    expect(calc.targetFor(DateTime(2026, 11, 12)), const Duration(hours: 8));
    expect(calc.targetFor(DateTime(2026, 11, 13)), const Duration(hours: 6));
    expect(calc.targetFor(DateTime(2026, 11, 14)), Duration.zero); // Samstag
  });

  test('Warnung, wenn die Summe nicht zu den Wochenstunden passt', () {
    final s = manual();
    expect(s.weeklyTargetMinutes, 40 * 60);
    expect(s.dailyMinutesMismatch, isFalse);
    s.dailyMinutes[5] = 5 * 60;
    expect(s.dailyMinutesMismatch, isTrue);
    s.weeklyHours = 39;
    expect(s.dailyMinutesMismatch, isFalse);
  });

  test('Erinnerung richtet sich nach der Zeit des Tages', () {
    final data = AppData(sessions: [
      WorkSession(id: 'a', start: DateTime(2026, 11, 9, 8)),
    ], absences: [], settings: manual());
    expect(targetReachedAt(data, at10), DateTime(2026, 11, 9, 17));
    final days = targetReminderDays(data, at10, days: 5);
    expect(days[DateTime(2026, 11, 9)], const Duration(hours: 9));
    expect(days[DateTime(2026, 11, 13)], const Duration(hours: 6));
  });

  test('Wird gespeichert und synchronisiert', () {
    final s = Settings.fromJson(
        jsonDecode(jsonEncode(manual().toJson())) as Map<String, dynamic>);
    expect(s.manualDailyHours, isTrue);
    expect(s.dailyMinutes, manual().dailyMinutes);
    final records =
        recordsOf(AppData(sessions: [], absences: [], settings: manual()));
    expect(records['c:manualDailyHours'], 'true');
    expect(jsonDecode(records['c:dailyMinutes']!), {
      '1': 540, '2': 540, '3': 480, '4': 480, '5': 360, //
    });
  });

  test('Ältere Zeiträume ohne manuellen Modus bleiben unverändert', () {
    final s = manual()
      ..periods = [
        SettingsPeriod(DateTime(2026, 10, 31), {
          'weeklyHours': 40.0,
          'dailyHours': 8.0,
          'workdays': [1, 2, 3, 4, 5],
        }),
      ];
    final calc = BalanceCalculator(
        AppData(sessions: [], absences: [], settings: s), at10);
    expect(calc.targetFor(DateTime(2026, 10, 30)), const Duration(hours: 8));
    expect(calc.targetFor(DateTime(2026, 11, 13)), const Duration(hours: 6));
  });
}
