import 'dart:convert';
import 'dart:io';

import 'package:antatime/models.dart';
import 'package:antatime/pdf_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  AppData data() => AppData(
        sessions: [
          WorkSession(
              id: 'a',
              start: DateTime(2026, 11, 2, 8),
              end: DateTime(2026, 11, 2, 12),
              note: 'Büro'),
          WorkSession(
              id: 'b',
              start: DateTime(2026, 11, 2, 12, 30),
              end: DateTime(2026, 11, 2, 17)),
        ],
        absences: [
          Absence(
              id: 'x',
              type: AbsenceType.vacation,
              from: DateTime(2026, 11, 3),
              to: DateTime(2026, 11, 4)),
          Absence(
              id: 'y',
              type: AbsenceType.sick,
              from: DateTime(2026, 11, 5),
              to: DateTime(2026, 11, 5),
              half: true),
        ],
        settings: Settings(
            startDate: DateTime(2026, 11, 2), startBalanceMinutes: 120),
      );

  test('Abgeschlossener Monat: Tage, Summen und Stundenkonto', () {
    final r = buildMonthReport(data(), DateTime(2026, 11, 17),
        now: DateTime(2026, 12, 15));

    expect(r.month, DateTime(2026, 11));
    expect(r.days, hasLength(30));
    expect(r.complete, isTrue);

    final mon = r.days[1];
    expect(mon.day, DateTime(2026, 11, 2));
    expect(mon.worked, const Duration(hours: 8, minutes: 30));
    expect(mon.breaks, const Duration(minutes: 30));
    expect(mon.diff, const Duration(minutes: 30));
    expect(mon.remark, 'Büro');

    // 1.11. liegt vor dem Erfassungsbeginn: keine Differenz.
    expect(r.days[0].diff, isNull);
    expect(r.days[2].remark, 'Urlaub');
    expect(r.days[4].remark, 'Krank (halb)');

    expect(r.balanceBefore, const Duration(hours: 2));
    expect(r.balanceAfter, r.balanceBefore! + r.diff);
    expect(r.absenceDays, {'Urlaub': 2.0, 'Krank': 0.5});
  });

  test('Laufender Monat zählt nur bis heute', () {
    final r = buildMonthReport(data(), DateTime(2026, 11),
        now: DateTime(2026, 11, 4, 9));

    expect(r.complete, isFalse);
    expect(r.lastCounted, DateTime(2026, 11, 4));
    expect(r.days[4].diff, isNull);
  });

  test('Monat vor dem Erfassungsbeginn ohne Stundenkonto', () {
    final r = buildMonthReport(data(), DateTime(2026, 10),
        now: DateTime(2026, 12, 15));

    expect(r.balanceBefore, isNull);
    expect(r.balanceAfter, isNull);
    expect(r.days.every((d) => d.diff == null), isTrue);
  });

  test('PDF wird mit Unicode-Schrift erzeugt', () async {
    pw.Font font(String file) => pw.Font.ttf(
        File('assets/fonts/$file').readAsBytesSync().buffer.asByteData());

    final r = buildMonthReport(data(), DateTime(2026, 11),
        now: DateTime(2026, 12, 15));
    final bytes = await renderMonthReport(r,
        regular: font('NotoSans-Regular.ttf'),
        bold: font('NotoSans-Bold.ttf'),
        name: 'Erika Mustermann',
        created: DateTime(2026, 12, 15, 10));

    expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
    expect(monthReportFileName(r.month), 'antatime-monatsbericht-2026-11.pdf');
  });
}
