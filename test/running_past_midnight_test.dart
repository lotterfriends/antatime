import 'package:antatime/csv_export.dart';
import 'package:antatime/models.dart';
import 'package:antatime/pdf_report.dart';
import 'package:antatime/project_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Läuft die Arbeitszeit über Mitternacht noch, gehört dem ersten Tag nur
/// der Teil bis Mitternacht – auch in den Stunden je Projekt.
void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  final now = DateTime(2026, 11, 3, 6);
  AppData data() => AppData(
        sessions: [
          WorkSession(
              id: 'a',
              start: DateTime(2026, 11, 2, 8),
              end: DateTime(2026, 11, 2, 14),
              projectId: 'p1'),
          WorkSession(
              id: 'b', start: DateTime(2026, 11, 2, 22), projectId: 'p2'),
        ],
        absences: [],
        settings:
            Settings(startDate: DateTime(2026, 11, 2), projectBooking: true),
        projects: [
          Project(id: 'p1', name: 'Webshop'),
          Project(id: 'p2', name: 'Support'),
        ],
      );
  const expected = {
    'Webshop': Duration(hours: 6),
    'Support': Duration(hours: 8),
  };

  test('CSV-Export', () {
    final lines = exportCsv(
            data(), DateTime(2026, 11, 2), DateTime(2026, 11, 3),
            now: now)
        .split('\r\n');
    expect(lines[1], contains('Webshop 6,00 | Support 2,00'));
    expect(lines[2], contains('Support 6,00'));
  });

  test('Monatsbericht', () {
    expect(buildMonthReport(data(), now, now: now).projects, expected);
  });

  test('Projektbericht', () {
    final r = buildProjectReport(data(), now, const ProjectReportScope.all(),
        now: now);
    expect(r.byProject, expected);
    expect(r.rows[1].end, DateTime(2026, 11, 3));
    expect(r.rows[2].end, now);
  });
}
