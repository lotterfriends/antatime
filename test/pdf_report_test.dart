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
    expect(r.today, DateTime(2026, 11, 4));
    expect(r.days[3].diff, isNotNull);
    expect(r.days[4].diff, isNull);
    // Soll bis heute: 2.–4.11. (8 h je Tag); das Soll des Monats ist mehr.
    expect(r.targetSoFar, const Duration(hours: 24));
    expect(r.target, greaterThan(r.targetSoFar));
    // Der halbe Krankheitstag am 5.11. liegt noch vor uns.
    expect(r.absenceDays, {'Urlaub': 2.0});
    expect(r.plannedAbsenceDays, {'Krank': 0.5});
  });

  test('Monat mit Erfassungsbeginn: Soll und Abwesenheiten erst ab dann', () {
    final d = data()..settings.startDate = DateTime(2026, 11, 4);
    final r = buildMonthReport(d, DateTime(2026, 11),
        now: DateTime(2026, 12, 15));

    // 2. und 3.11. liegen vor dem Erfassungsbeginn: kein Soll, keine
    // Differenz, der Urlaub am 3.11. zählt nicht.
    expect(r.days[1].target, Duration.zero);
    expect(r.days[2].target, Duration.zero);
    expect(r.days[3].target, const Duration(hours: 8));
    expect(r.absenceDays, {'Urlaub': 1.0, 'Krank': 0.5});
    // Soll: 4.–30.11. sind 19 Arbeitstage.
    expect(r.target, const Duration(hours: 19 * 8));
    // Die Arbeit am 2.11. bleibt sichtbar.
    expect(r.days[1].worked, const Duration(hours: 8, minutes: 30));
  });

  test('Erfassungsbeginn in der Zukunft: laufender Monat ist offen', () {
    final d = data()..settings.startDate = DateTime(2027, 1, 1);
    final r = buildMonthReport(d, DateTime(2026, 12),
        now: DateTime(2026, 12, 15));

    expect(r.complete, isFalse);
    expect(r.target, Duration.zero);
  });

  test('Pause enthält den gesetzlichen Abzug, Projekte netto', () {
    final d = AppData(
      sessions: [
        WorkSession(
            id: 'a',
            start: DateTime(2026, 11, 2, 8),
            end: DateTime(2026, 11, 2, 12),
            projectId: 'p'),
        WorkSession(
            id: 'b',
            start: DateTime(2026, 11, 2, 12, 5),
            end: DateTime(2026, 11, 2, 14, 35)),
      ],
      absences: [],
      projects: [Project(id: 'p', name: 'Kunde')],
      settings: Settings(
        startDate: DateTime(2026, 11, 1),
        labourLaw: true,
        labourLawDeductBreaks: true,
        projectBooking: true,
      ),
    );
    final r = buildMonthReport(d, DateTime(2026, 11),
        now: DateTime(2026, 12, 15));
    final day = r.days[1];

    // 6:30 h erfasst, 5 Minuten Lücke zählen nicht als Pause nach § 4:
    // 30 Minuten Pausenabzug, also 6:00 h Arbeitszeit.
    expect(day.worked, const Duration(hours: 6));
    // Beginn bis Ende 6:35 h = Arbeitszeit + Pause.
    expect(day.breaks, const Duration(minutes: 35));
    expect(day.end!.difference(day.start!), day.worked + day.breaks);
    // Die Projekte ergeben zusammen die Arbeitszeit.
    expect(r.projects.values.fold(Duration.zero, (a, b) => a + b),
        const Duration(hours: 6));
  });

  test('Nicht darstellbare Zeichen werden zu „?“', () {
    final clean = pdfTextCleaner(pw.Font.ttf(
        File('assets/fonts/NotoSans-Regular.ttf')
            .readAsBytesSync()
            .buffer
            .asByteData()));

    expect(clean('Release 🚀'), 'Release ?');
    expect(clean('Team 👩‍👩‍👧 ok'), 'Team ? ok');
    expect(clean('Müller – § 4 · −1:30'), 'Müller – § 4 · -1:30');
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
