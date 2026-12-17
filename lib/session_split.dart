import 'models.dart';

/// Ein weiterer Abschnitt beim Aufteilen einer Arbeitszeit: ab der Uhrzeit
/// [minute] (Minuten seit Mitternacht) im Projekt [projectId] (`null` =
/// Standardprojekt). [id] wird beim Anlegen des Abschnitts vergeben, damit
/// ein zweiter Klick auf „Speichern“ keinen zweiten Eintrag anlegt.
class SplitCut {
  SplitCut({required this.id, required this.minute, this.projectId});

  final String id;
  int minute;
  String? projectId;
}

/// Ergebnis von [splitSession]: die Abschnitte in zeitlicher Reihenfolge
/// oder eine Fehlermeldung.
typedef SplitResult = ({List<WorkSession> parts, String? error});

/// Teilt [session] an den Uhrzeiten aus [cuts] in direkt aneinandergrenzende
/// Arbeitszeiten – ohne Lücke, also ohne Pause. Der erste Abschnitt behält
/// ID, Beginn, Projekt und Notiz von [session]; die weiteren bekommen die
/// ID und das Projekt ihres [SplitCut] und keine Notiz (sonst stünde sie
/// mehrfach in Export und Bericht). Das Datenmodell bleibt so unverändert:
/// Sync, CSV und ältere App-Versionen sehen einfach mehrere Arbeitszeiten,
/// wie beim Projektwechsel bei laufender Zeit.
///
/// Eine Uhrzeit gilt am Tag des Beginns, liegt sie davor (über Mitternacht),
/// am Folgetag. Sie muss nach dem Beginn und vor dem Ende liegen – bei einer
/// laufenden Arbeitszeit vor [now]; der letzte Abschnitt läuft dann weiter.
/// Die Reihenfolge in [cuts] ist egal.
SplitResult splitSession(
    WorkSession session, List<SplitCut> cuts, DateTime now) {
  if (cuts.isEmpty) return (parts: [session], error: null);
  final day = dayOf(session.start);
  final end = session.end ?? now;
  final timed = <(DateTime, SplitCut)>[];
  for (final c in cuts) {
    var t = DateTime(day.year, day.month, day.day, 0, c.minute);
    if (!t.isAfter(session.start)) {
      t = DateTime(day.year, day.month, day.day + 1, 0, c.minute);
    }
    if (!t.isAfter(session.start) || !t.isBefore(end)) {
      return (
        parts: const <WorkSession>[],
        error: 'Abschnitt ab ${_hm(c.minute)} liegt nicht in der Arbeitszeit.',
      );
    }
    timed.add((t, c));
  }
  timed.sort((a, b) => a.$1.compareTo(b.$1));
  for (var i = 1; i < timed.length; i++) {
    if (timed[i].$1 == timed[i - 1].$1) {
      return (
        parts: const <WorkSession>[],
        error: 'Zwei Abschnitte beginnen um ${_hm(timed[i].$2.minute)}.',
      );
    }
  }
  final parts = <WorkSession>[
    session.copy()..end = timed.first.$1,
  ];
  for (var i = 0; i < timed.length; i++) {
    final (start, cut) = timed[i];
    parts.add(WorkSession(
      id: cut.id,
      start: start,
      end: i + 1 < timed.length ? timed[i + 1].$1 : session.end,
      projectId: cut.projectId,
    ));
  }
  return (parts: parts, error: null);
}

String _hm(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:'
    '${(minute % 60).toString().padLeft(2, '0')}';
