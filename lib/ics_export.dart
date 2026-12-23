import 'dart:convert';

import 'models.dart';

/// Kalenderdatei (iCalendar, RFC 5545) mit je einem ganztägigen Termin pro
/// Abwesenheit, zum Import in Google Kalender, Apple Kalender, Outlook usw.
///
/// Die Kennung (`UID`) eines Termins hängt an der Abwesenheit: Kalender
/// erkennen ihn beim nächsten Import wieder, statt ihn doppelt anzulegen.
/// `SEQUENCE` steigt mit der Zeit, damit dabei der neuere Stand gilt.
///
/// Notizen können Privates enthalten und kommen nur mit [notes] hinein; der
/// Name von Ferien/Schließzeiten steht immer im Titel.
String exportIcs(Iterable<Absence> absences,
    {bool notes = false, DateTime? now}) {
  final stamp = (now ?? DateTime.now()).toUtc();
  final sequence = stamp.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute;
  final sorted = absences.toList()..sort((a, b) => a.from.compareTo(b.from));
  final lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//AnTaTime//Abwesenheiten//DE',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    for (final a in sorted) ...[
      'BEGIN:VEVENT',
      'UID:${_text(a.id)}@antatime',
      'DTSTAMP:${_utc(stamp)}',
      'SEQUENCE:$sequence',
      'DTSTART;VALUE=DATE:${_date(a.from)}',
      // Das Ende zählt bei ganztägigen Terminen nicht mehr mit.
      'DTEND;VALUE=DATE:'
          '${_date(DateTime(a.to.year, a.to.month, a.to.day + 1))}',
      'SUMMARY:${_text(a.label)}',
      if (notes && !a.isNamed && (a.note ?? '').isNotEmpty)
        'DESCRIPTION:${_text(a.note!)}',
      // Ferien und Schließzeiten sind nur eine Markierung: nicht „beschäftigt“.
      'TRANSP:${a.isClosure ? 'TRANSPARENT' : 'OPAQUE'}',
      'END:VEVENT',
    ],
    'END:VCALENDAR',
  ];
  return '${lines.map(_fold).join('\r\n')}\r\n';
}

String _date(DateTime d) => dayKey(d).replaceAll('-', '');

String _utc(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${_date(d)}T${two(d.hour)}${two(d.minute)}${two(d.second)}Z';
}

/// Freitext nach RFC 5545: Sonderzeichen maskieren, Zeilenumbrüche als `\n`.
String _text(String v) => v
    .replaceAll(r'\', r'\\')
    .replaceAll(';', r'\;')
    .replaceAll(',', r'\,')
    .replaceAll(RegExp(r'\r\n|\r|\n'), r'\n');

/// Bricht Zeilen über 75 Byte um (Fortsetzung beginnt mit einem Leerzeichen),
/// ohne ein Zeichen in der Mitte zu teilen.
String _fold(String line) {
  final out = StringBuffer();
  var length = 0;
  for (final rune in line.runes) {
    final char = String.fromCharCode(rune);
    final bytes = utf8.encode(char).length;
    if (length + bytes > 75) {
      out.write('\r\n ');
      length = 1;
    }
    out.write(char);
    length += bytes;
  }
  return out.toString();
}
