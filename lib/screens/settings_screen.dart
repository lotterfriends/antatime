import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../click_cursor.dart';
import '../desktop/autostart.dart';
import '../desktop/desktop_notifications.dart';
import '../format.dart';
import '../models.dart';
import '../school_holidays.dart';
import '../notification_service.dart';
import '../presence.dart';
import '../tray_icon_style.dart';
import '../tray_service.dart';
import '../update/store_update.dart';
import '../update/update_service.dart';
import '../widgets/autostart_tile.dart';
import '../widgets/backup_tiles.dart';
import '../widgets/presence_tiles.dart';
import '../widgets/reset_tile.dart';
import '../widgets/sloth_drop.dart';
import '../widgets/store_update_tile.dart';
import '../widgets/sync_tiles.dart';
import '../widgets/time_field.dart';
import '../widgets/update_tiles.dart';
import '../widgets/value_tile.dart';
import 'projects_screen.dart';
import '../widgets/project_color.dart';

/// Speichert eine Einstellung. Gilt eine Änderung am Stundenkonto erst ab
/// heute (siehe [AppState.updateSettings]), lässt sie sich per Snackbar auch
/// rückwirkend anwenden.
Future<void> _updateSettings(
    BuildContext context, void Function(Settings s) change) async {
  final state = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  if (!await state.updateSettings(change)) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: const Text(
          'Gilt ab heute – das Stundenkonto bis gestern bleibt unverändert.'),
      duration: const Duration(seconds: 10),
      action: SnackBarAction(
        label: 'Rückwirkend',
        onPressed: state.applySettingsRetroactively,
      ),
    ));
}

/// Schaltet das Buchen auf Projekte aus. Sind Arbeitszeiten auf Projekte
/// gebucht, wird vorher gefragt, ob der Projektname in ihre Notiz
/// geschrieben werden soll – ausgeschaltet zeigt ihn sonst nichts mehr an.
Future<void> _disableProjects(BuildContext context) async {
  final state = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  final booked = state.data.bookedOnProjects();
  var writeNotes = false;
  if (booked > 0) {
    final answer = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Projekte in die Notizen schreiben?'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            '${booked == 1 ? 'Eine Arbeitszeit ist' : '$booked Arbeitszeiten sind'} '
            'auf Projekte gebucht. Ohne Projekte wird das nicht mehr '
            'angezeigt – auf Wunsch schreibt AnTaTime den Projektnamen '
            '(„Projekt: Name“) in die Notiz der jeweiligen Arbeitszeit.\n\n'
            'Die Buchungen bleiben in jedem Fall gespeichert und sind wieder '
            'da, sobald Projekte erneut eingeschaltet werden.'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Abbrechen')),
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Nein')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('In Notizen schreiben')),
        ],
      ),
    );
    if (answer == null) return;
    writeNotes = answer;
  }
  showSkippedProjectNotes(
      messenger, await state.disableProjectBooking(writeNotes: writeNotes));
}

/// Kurzfassung der Standardprojekte je Wochentag, z. B. „Mo: Kunde A · Fr:
/// Angebot“.
String _weekdayProjectsSummary(AppData data) {
  final parts = [
    for (var wd = 1; wd <= 7; wd++)
      if (data.activeProjectById(data.settings.weekdayProjects[wd])
          case final p?)
        '${weekdayShort[wd - 1]}: ${p.name}',
  ];
  return parts.isEmpty
      ? 'An allen Tagen „${data.projectName(null)}“'
      : '${parts.join(' · ')} – sonst „${data.projectName(null)}“';
}

/// Dialog: je Wochentag das Projekt wählen, in dem ein Start ohne Auswahl
/// beginnt.
Future<void> _editWeekdayProjects(BuildContext context) async {
  final data = context.read<AppState>().data;
  const none = '';
  final chosen = {
    for (var wd = 1; wd <= 7; wd++)
      wd: data.activeProjectById(data.settings.weekdayProjects[wd])?.id ??
          none,
  };
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('Standardprojekt je Wochentag'),
        content: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('An diesen Tagen beginnt ein Start ohne Auswahl '
                    'im gewählten Projekt.'),
                const SizedBox(height: 8),
                for (var wd = 1; wd <= 7; wd++)
                  Row(
                    children: [
                      SizedBox(
                          width: 104, child: Text(_weekdayLong[wd - 1])),
                      Expanded(
                        child: DropdownButton<String>(
                          value: chosen[wd],
                          isExpanded: true,
                          items: [
                            DropdownMenuItem(
                              value: none,
                              child: ProjectLabel(data: data, id: null),
                            ),
                            for (final p in data.activeProjects)
                              DropdownMenuItem(
                                value: p.id,
                                child: ProjectLabel(data: data, id: p.id),
                              ),
                          ],
                          onChanged: (v) =>
                              setState(() => chosen[wd] = v ?? none),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('OK')),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  await _updateSettings(
      context,
      (x) => x.weekdayProjects = {
            for (final e in chosen.entries)
              if (e.value != none) e.key: e.value,
          });
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = state.data.settings;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: ListView(
        children: [
          _Section('Stundenkonto'),
          ValueTile(
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: const Text('Startwert'),
            subtitle: const Text('Übertrag beim Erfassungsbeginn'),
            trailing: Text('${formatSigned(Duration(minutes: s.startBalanceMinutes))} h',
                style: theme.textTheme.titleMedium),
            onTap: () async {
              final v = await _askHours(
                context,
                title: 'Startwert Stundenkonto',
                hint: 'z. B. 12:30 oder -4',
                initial: formatSigned(Duration(minutes: s.startBalanceMinutes))
                    .replaceAll('−', '-'),
                allowNegative: true,
              );
              if (v != null) {
                if (!context.mounted) return;
                await _updateSettings(context, (x) => x.startBalanceMinutes = v);
              }
            },
          ),
          ValueTile(
            leading: const Icon(Icons.flag_outlined),
            title: const Text('Erfassungsbeginn'),
            subtitle: const Text('Ab diesem Tag wird das Konto berechnet'),
            trailing: Text(formatDateShort(s.startDate),
                style: theme.textTheme.titleMedium),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: s.startDate,
                firstDate: DateTime(2000),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (d != null && context.mounted) await _updateSettings(context, (x) => x.startDate = d);
            },
          ),
          _Section('Arbeitszeit'),
          const _WorkTimeModels(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              'An Arbeitstagen ohne Eintrag werden die Tagesstunden vom '
              'Stundenkonto abgezogen. Arbeit an freien Tagen zählt komplett '
              'als Überstunden.',
              style: theme.textTheme.bodySmall,
            ),
          ),
          ValueTile(
            leading: const Icon(Icons.more_time),
            title: const Text('Faktor für Arbeit an Abwesenheitstagen'),
            subtitle: const Text(
                'An Feiertagen, im Urlaub, bei anderer Abwesenheit und an '
                'freien Tagen (z. B. am Wochenende), z. B. 1,5 oder 2'),
            trailing: Text('× ${formatFactor(s.absenceWorkFactor)}',
                style: theme.textTheme.titleMedium),
            onTap: () async {
              final v = await _askFactor(context, s.absenceWorkFactor);
              if (v != null) {
                if (!context.mounted) return;
                await _updateSettings(context, (x) => x.absenceWorkFactor = v);
              }
            },
          ),
          SettingSwitchTile(
            secondary: const Icon(Icons.nightlight_outlined),
            title: const Text('Faktor für Arbeit am Abend'),
            subtitle: Text(s.lateWorkMinutes == null
                ? 'Arbeit ab einer bestimmten Uhrzeit zählt mehrfach'
                : 'Arbeit ab ${formatMinutesOfDay(s.lateWorkMinutes!)} Uhr '
                    'zählt × ${formatFactor(s.lateWorkFactor)}'),
            value: s.lateWorkMinutes != null,
            onChanged: (v) async {
              if (!v) {
                await _updateSettings(context, (x) => x.lateWorkMinutes = null);
                return;
              }
              final m = await _pickTime(context, 20 * 60, 'Faktor gilt ab');
              if (m == null || !context.mounted) return;
              final f = await _askFactor(
                  context, s.lateWorkFactor == 1 ? 1.5 : s.lateWorkFactor,
                  lateWork: true);
              if (f == null) return;
              if (!context.mounted) return;
              await _updateSettings(context, (x) {
                x.lateWorkMinutes = m;
                x.lateWorkFactor = f;
              });
            },
          ),
          if (s.lateWorkMinutes != null) ...[
            ValueTile(
              leading: const SizedBox(width: 24),
              title: const Text('Ab Uhrzeit'),
              trailing: Text('${formatMinutesOfDay(s.lateWorkMinutes!)} Uhr',
                  style: theme.textTheme.titleMedium),
              onTap: () async {
                final m = await _pickTime(
                    context, s.lateWorkMinutes!, 'Faktor gilt ab');
                if (m != null) {
                  if (!context.mounted) return;
                  await _updateSettings(context, (x) => x.lateWorkMinutes = m);
                }
              },
            ),
            ValueTile(
              leading: const SizedBox(width: 24),
              title: const Text('Faktor'),
              trailing: Text('× ${formatFactor(s.lateWorkFactor)}',
                  style: theme.textTheme.titleMedium),
              onTap: () async {
                final v = await _askFactor(context, s.lateWorkFactor,
                    lateWork: true);
                if (v != null) {
                  if (!context.mounted) return;
                  await _updateSettings(context, (x) => x.lateWorkFactor = v);
                }
              },
            ),
          ],
          if (s.absenceWorkFactor > 1 &&
              s.lateWorkMinutes != null &&
              s.lateWorkFactor > 1)
            SettingSwitchTile(
              secondary: const Icon(Icons.add_circle_outline),
              title: const Text('Faktoren addieren'),
              subtitle: Text(_stackExample(s)),
              value: s.stackWorkFactors,
              onChanged: (v) =>
                  _updateSettings(context, (x) => x.stackWorkFactors = v),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              'Faktoren gelten nur für die Arbeitszeit, nicht für Pausen.',
              style: theme.textTheme.bodySmall,
            ),
          ),
          _Section('Projekte'),
          SettingSwitchTile(
            secondary: const Icon(Icons.folder_outlined),
            title: const Text('Auf Projekte buchen'),
            subtitle: Text(s.projectBooking
                ? 'Beim Start ein Projekt wählen – ohne Auswahl zählt die '
                    'Zeit zu „${state.data.projectName(null)}“'
                : 'Beim Start ein Projekt wählen'),
            value: s.projectBooking,
            onChanged: (v) => v
                ? _updateSettings(context, (x) => x.projectBooking = true)
                : _disableProjects(context),
          ),
          if (s.projectBooking)
            ValueTile(
              leading: const Icon(Icons.edit_note),
              title: const Text('Projekte verwalten'),
              subtitle: Text([
                switch (state.data.activeProjects.length) {
                  0 => 'Nur das Standardprojekt',
                  1 => 'Standardprojekt und 1 weiteres',
                  final n => 'Standardprojekt und $n weitere',
                },
                if (state.data.archivedProjectList.length case final n
                    when n > 0)
                  '$n archiviert',
              ].join(' · ')),
              trailing: const Icon(Icons.chevron_right),
              keepTrailing: true,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const ProjectsScreen())),
            ),
          if (s.projectBooking)
            SettingSwitchTile(
              secondary: const Icon(Icons.palette_outlined),
              title: const Text('Projektfarben'),
              subtitle: Text(s.projectColors
                  ? 'Jedes Projekt hat eine Farbe – zu sehen in der Auswahl, '
                      'im Zeitstrahl und bei den Arbeitszeiten. Ändern unter '
                      '„Projekte verwalten“'
                  : 'Projekte auf einen Blick an ihrer Farbe erkennen – sie '
                      'wird automatisch vergeben'),
              value: s.projectColors,
              onChanged: (v) => context.read<AppState>().setProjectColors(v),
            ),
          if (s.projectBooking)
            SettingSwitchTile(
              secondary: const Icon(Icons.replay),
              title: const Text('Nach Pause im letzten Projekt weiter'),
              subtitle: Text(s.resumeLastProject
                  ? 'Nach einer Pause ist das letzte Projekt des Tages '
                      'vorausgewählt – nach Feierabend wieder '
                      '„${state.data.projectName(null)}“'
                  : 'Jeder Start beginnt mit '
                      '„${state.data.projectName(null)}“'),
              value: s.resumeLastProject,
              onChanged: (v) =>
                  _updateSettings(context, (x) => x.resumeLastProject = v),
            ),
          if (s.projectBooking)
            ValueTile(
              leading: const Icon(Icons.calendar_view_week),
              title: const Text('Standardprojekt je Wochentag'),
              subtitle: Text(state.data.activeProjects.isEmpty
                  ? 'Dafür zuerst Projekte anlegen'
                  : _weekdayProjectsSummary(state.data)),
              enabled: state.data.activeProjects.isNotEmpty,
              onTap: () => _editWeekdayProjects(context),
            ),
          _Section('Pause'),
          SettingSwitchTile(
            secondary: const Icon(Icons.free_breakfast_outlined),
            title: const Text('Automatische Pause'),
            subtitle: Text(s.autoBreak
                ? 'Läuft die Arbeitszeit um '
                    '${formatMinutesOfDay(s.autoBreakMinutes)} Uhr, wird sie '
                    'für ${s.autoBreakLength} Minuten pausiert und danach '
                    'fortgesetzt (nur dieses Gerät)'
                : 'Zu einer festen Uhrzeit pausieren und danach '
                    'automatisch fortsetzen (nur dieses Gerät)'),
            value: s.autoBreak,
            onChanged: (v) => _updateSettings(context, (x) => x.autoBreak = v),
          ),
          if (s.autoBreak) ...[
            ValueTile(
              leading: const SizedBox(width: 24),
              title: const Text('Beginn der Pause'),
              trailing: Text('${formatMinutesOfDay(s.autoBreakMinutes)} Uhr',
                  style: theme.textTheme.titleMedium),
              onTap: () async {
                final m = await _pickTime(
                    context, s.autoBreakMinutes, 'Pause beginnt um');
                if (m != null) {
                  if (!context.mounted) return;
                  await _updateSettings(context, (x) => x.autoBreakMinutes = m);
                }
              },
            ),
            ValueTile(
              leading: const SizedBox(width: 24),
              title: const Text('Länge der Pause'),
              trailing: Text('${s.autoBreakLength} min',
                  style: theme.textTheme.titleMedium),
              onTap: () async {
                final m = await _askMinutes(context, s.autoBreakLength);
                if (m != null) {
                  if (!context.mounted) return;
                  await _updateSettings(context, (x) => x.autoBreakLength = m);
                }
              },
            ),
          ],
          if (NotificationService.instance.supported ||
              DesktopNotifications.supported) ...[
            SettingSwitchTile(
              secondary: const Icon(Icons.notifications_active_outlined),
              title: const Text('Erinnerung am Ende der Pause'),
              subtitle: Text(s.breakReminder
                  ? 'Beginnt zwischen '
                      '${formatMinutesOfDay(s.breakReminderFrom)} und '
                      '${formatMinutesOfDay(s.breakReminderUntil)} Uhr eine '
                      'Pause, nach ${s.breakReminderLength} Minuten mit '
                      '„Weiterarbeiten“ benachrichtigen (nur dieses Gerät)'
                  : 'Beginnt in einem Zeitraum (z. B. 12:00–13:00 Uhr) eine '
                      'Pause, nach ihrer Länge mit Knopf zum Weiterarbeiten '
                      'benachrichtigen (nur dieses Gerät)'),
              value: s.breakReminder,
              onChanged: (v) async {
                await _updateSettings(context, (x) => x.breakReminder = v);
                if (v) await DesktopNotifications.instance.requestPermission();
              },
            ),
            if (s.breakReminder) ...[
              ValueTile(
                leading: const SizedBox(width: 24),
                title: const Text('Zeitraum'),
                subtitle: const Text('In dem die Pause beginnen muss'),
                trailing: Text(
                    '${formatMinutesOfDay(s.breakReminderFrom)} – '
                    '${formatMinutesOfDay(s.breakReminderUntil)} Uhr',
                    style: theme.textTheme.titleMedium),
                onTap: () async {
                  final r = await _pickPeriod(
                      context, s.breakReminderFrom, s.breakReminderUntil);
                  if (r != null) {
                    if (!context.mounted) return;
                    await _updateSettings(context, (x) {
                      x.breakReminderFrom = r.$1;
                      x.breakReminderUntil = r.$2;
                    });
                  }
                },
              ),
              ValueTile(
                leading: const SizedBox(width: 24),
                title: const Text('Erinnern nach'),
                trailing: Text('${s.breakReminderLength} min',
                    style: theme.textTheme.titleMedium),
                onTap: () async {
                  final m = await _askMinutes(context, s.breakReminderLength,
                      title: 'Erinnern nach');
                  if (m != null) {
                    if (!context.mounted) return;
                    await _updateSettings(
                        context, (x) => x.breakReminderLength = m);
                  }
                },
              ),
            ],
          ],
          _Section('Arbeitszeitgesetz'),
          SettingSwitchTile(
            secondary: const Icon(Icons.gavel_outlined),
            title: const Text('Hinweise nach Arbeitszeitgesetz'),
            subtitle: const Text('Auf zu lange Tage, zu kurze Ruhezeit und '
                'fehlende Pausen hinweisen'),
            value: s.labourLaw,
            onChanged: (v) => _updateSettings(context, (x) => x.labourLaw = v),
          ),
          if (s.labourLaw) ...[
            SettingSwitchTile(
              secondary: const SizedBox(width: 24),
              title: const Text('Mehr als 10 Stunden am Tag'),
              subtitle: const Text('§ 3: höchstens 10 Stunden Arbeitszeit'),
              value: s.labourLawMaxDay,
              onChanged: (v) =>
                  _updateSettings(context, (x) => x.labourLawMaxDay = v),
            ),
            SettingSwitchTile(
              secondary: const SizedBox(width: 24),
              title: const Text('Ruhezeit unter 11 Stunden'),
              subtitle:
                  const Text('§ 5: mindestens 11 Stunden seit dem letzten '
                      'Feierabend'),
              value: s.labourLawRest,
              onChanged: (v) =>
                  _updateSettings(context, (x) => x.labourLawRest = v),
            ),
            SettingSwitchTile(
              secondary: const SizedBox(width: 24),
              title: const Text('Fehlende Pause'),
              subtitle: const Text('§ 4: 30 Minuten nach 6 Stunden, '
                  '45 Minuten nach 9 Stunden (je mindestens 15 Minuten)'),
              value: s.labourLawBreaks,
              onChanged: (v) =>
                  _updateSettings(context, (x) => x.labourLawBreaks = v),
            ),
            SettingSwitchTile(
              secondary: const SizedBox(width: 24),
              title: const Text('Fehlende Pause abziehen'),
              subtitle: Text(s.labourLawDeductBreaks
                  ? 'Fehlt Pause nach § 4, wird sie von der Arbeitszeit '
                      'abgezogen – nur so viel wie nötig. Die automatische '
                      'Pause zählt dabei mit, nichts wird doppelt abgezogen'
                  : 'Fehlende Pause nach § 4 von der Arbeitszeit abziehen'),
              value: s.labourLawDeductBreaks,
              onChanged: (v) =>
                  _updateSettings(context, (x) => x.labourLawDeductBreaks = v),
            ),
          ],
          _Section('Feiertage'),
          ValueTile(
            leading: const Icon(Icons.celebration_outlined),
            title: const Text('Bundesland'),
            subtitle: const Text(
                'Gesetzliche Feiertage zählen automatisch als Abwesenheit'),
            trailing: Text(s.federalState?.label ?? 'Keins',
                style: theme.textTheme.titleMedium),
            onTap: () async {
              final v = await _pickFederalState(context, s.federalState);
              if (v != null) {
                if (!context.mounted) return;
                await _updateSettings(context, 
                    (x) => x.federalState = v.state);
              }
            },
          ),
          ValueTile(
            leading: const Icon(Icons.school_outlined),
            title: const Text('Schulferien'),
            subtitle: Text(s.schoolHolidayState == null
                ? 'Im Kalender der Abwesenheiten anzeigen – ohne Wirkung '
                    'aufs Stundenkonto'
                : 'Im Kalender der Abwesenheiten, ohne Wirkung aufs '
                    'Stundenkonto · hinterlegt bis '
                    '${schoolHolidaysKnownUntil(s.schoolHolidayState!) ?? '–'}'),
            trailing: Text(s.schoolHolidayState?.label ?? 'Aus',
                style: theme.textTheme.titleMedium),
            onTap: () async {
              final v = await _pickFederalState(
                  context, s.schoolHolidayState,
                  title: 'Schulferien',
                  none: 'Aus (keine Schulferien)');
              if (v != null) {
                if (!context.mounted) return;
                await _updateSettings(
                    context, (x) => x.schoolHolidayState = v.state);
              }
            },
          ),
          _DayOffTile(
            icon: Icons.park_outlined,
            title: 'Heiligabend',
            value: s.christmasEve,
            onChanged: (v) =>
                _updateSettings(context, (x) => x.christmasEve = v),
          ),
          _DayOffTile(
            icon: Icons.nightlife_outlined,
            title: 'Silvester',
            value: s.newYearsEve,
            onChanged: (v) =>
                _updateSettings(context, (x) => x.newYearsEve = v),
          ),
          if (NotificationService.instance.supported ||
              DesktopNotifications.supported)
            _Section('Benachrichtigung'),
          if (NotificationService.instance.supported) ...[
            SettingSwitchTile(
              secondary: const Icon(Icons.notifications_outlined),
              title: const Text('Start/Pause in der Benachrichtigung'),
              subtitle: const Text(
                  'Arbeitszeit direkt im Benachrichtigungsbereich steuern – '
                  'solange sie läuft, sonst nur an Arbeitstagen im '
                  'eingestellten Zeitraum'),
              value: s.showNotification,
              onChanged: (v) =>
                  _updateSettings(context, (x) => x.showNotification = v),
            ),
            if (s.showNotification)
              ValueTile(
                leading: const SizedBox(width: 24),
                title: const Text('Zeitraum'),
                subtitle: const Text('In dem die Benachrichtigung an '
                    'Arbeitstagen auch ohne laufende Arbeitszeit erscheint '
                    '(nicht an Feiertagen und bei Abwesenheit)'),
                trailing: Text(
                    '${formatMinutesOfDay(s.notificationFrom)} – '
                    '${formatMinutesOfDay(s.notificationUntil)} Uhr',
                    style: theme.textTheme.titleMedium),
                onTap: () async {
                  final r = await _pickPeriod(
                    context,
                    s.notificationFrom,
                    s.notificationUntil,
                    title: 'Zeitraum der Benachrichtigung',
                    hint: 'Außerhalb dieses Zeitraums erscheint die '
                        'Benachrichtigung nur, solange die Arbeitszeit läuft.',
                  );
                  if (r != null) {
                    if (!context.mounted) return;
                    await _updateSettings(context, (x) {
                      x.notificationFrom = r.$1;
                      x.notificationUntil = r.$2;
                    });
                  }
                },
              ),
            if (s.showNotification &&
                defaultTargetPlatform == TargetPlatform.android)
              SettingSwitchTile(
                secondary: const Icon(Icons.autorenew),
                title: const Text('Animiertes Symbol'),
                subtitle: const Text('Solange die Zeit läuft, dreht sich in '
                    'der Statusleiste ein Pfeil um die Uhr. Das Gerät zeichnet '
                    'die Statusleiste dann ständig neu – das kostet spürbar '
                    'Leistung und Akku.'),
                value: state.animatedStatusIcon,
                onChanged: state.setAnimatedStatusIcon,
              ),
            SettingSwitchTile(
              secondary: const Icon(Icons.alarm),
              title: const Text('Erinnerung zum Start'),
              subtitle: const Text('An Arbeitstagen erinnern, falls die '
                  'Zeiterfassung noch nicht gestartet wurde (nicht an '
                  'Feiertagen und bei Abwesenheit)'),
              value: s.reminderMinutes != null,
              onChanged: (v) async {
                if (!v) {
                  await _updateSettings(context, (x) => x.reminderMinutes = null);
                  return;
                }
                final m = await _pickReminderTime(context, 9 * 60);
                if (m != null) {
                  if (!context.mounted) return;
                  await _updateSettings(context, (x) => x.reminderMinutes = m);
                }
              },
            ),
            if (s.reminderMinutes != null)
              ValueTile(
                leading: const SizedBox(width: 24),
                title: const Text('Uhrzeit der Erinnerung'),
                trailing: Text('${formatMinutesOfDay(s.reminderMinutes!)} Uhr',
                    style: theme.textTheme.titleMedium),
                onTap: () async {
                  final m =
                      await _pickReminderTime(context, s.reminderMinutes!);
                  if (m != null) {
                    if (!context.mounted) return;
                    await _updateSettings(context, (x) => x.reminderMinutes = m);
                  }
                },
              ),
          ],
          if (NotificationService.instance.supported ||
              DesktopNotifications.supported)
            SettingSwitchTile(
              secondary: const Icon(Icons.flag_outlined),
              title: const Text('Erinnerung bei Erreichen der Tagesstunden'),
              subtitle: Text(s.manualDailyHours
                  ? 'Benachrichtigen, sobald an Arbeitstagen die für den Tag '
                      'festgelegten Stunden gearbeitet sind (nicht an '
                      'Feiertagen und bei Abwesenheit)'
                  : 'Benachrichtigen, sobald an Arbeitstagen '
                      '${formatDuration(Duration(minutes: s.dailyTargetMinutes))} h '
                      'gearbeitet sind (nicht an Feiertagen und bei Abwesenheit)'),
              value: s.targetReminder,
              onChanged: (v) async {
                await _updateSettings(context, (x) => x.targetReminder = v);
                if (v) await DesktopNotifications.instance.requestPermission();
              },
            ),
          if (NotificationService.instance.supported ||
              DesktopNotifications.supported)
            SettingSwitchTile(
              secondary: const Icon(Icons.sports_score_outlined),
              title: const Text('Erinnerung bei Erreichen der Wochenstunden'),
              subtitle: const Text(
                  'Benachrichtigen, sobald das Soll der Woche (Montag bis '
                  'Sonntag) gearbeitet ist – Feiertage und Abwesenheiten '
                  'verringern es'),
              value: s.weekTargetReminder,
              onChanged: (v) async {
                await _updateSettings(
                    context, (x) => x.weekTargetReminder = v);
                if (v) await DesktopNotifications.instance.requestPermission();
              },
            ),
          if (PresenceService.instance.supported) ...[
            _Section(PresenceService.instance.wifiSupported
                ? 'Arbeitsort und Arbeits-WLAN'
                : 'Arbeitsort'),
            const PresenceTiles(),
          ],
          if (TrayService.supported) ...[
            _Section('Infobereich'),
            SettingSwitchTile(
              secondary: const Icon(Icons.schedule_outlined),
              title: const Text('Symbol im Infobereich (Tray)'),
              subtitle: const Text('Start/Pause und Feierabend über das '
                  'Symbol; Schließen des Fensters minimiert in den '
                  'Infobereich'),
              value: s.showNotification,
              onChanged: (v) =>
                  _updateSettings(context, (x) => x.showNotification = v),
            ),
            if (s.showNotification && TrayService.iconStyleSupported)
              ValueTile(
                leading: const SizedBox(width: 24),
                title: const Text('Darstellung des Symbols'),
                subtitle: const Text('Einfarbig passt besser zu hellen '
                    'bzw. dunklen Leisten'),
                trailing: _TrayIconPreview(state.trayIconStyle),
                onTap: () async {
                  final v = await _pickTrayIconStyle(
                      context, state.trayIconStyle);
                  if (v != null) await state.setTrayIconStyle(v);
                },
              ),
          ],
          _Section('Darstellung'),
          _ThemeModeTile(
            value: state.themeMode,
            onChanged: state.setThemeMode,
          ),
          if (Autostart.instance.supported) ...[
            _Section('Programmstart'),
            // Lädt seinen Stand selbst: nach dem Zurücksetzen neu aufbauen.
            AutostartTile(key: ValueKey(state.resets)),
          ],
          _Section('Synchronisation'),
          const SyncTiles(),
          _Section('Daten'),
          const BackupTiles(),
          const ResetTile(),
          if (UpdateService.instance.supported) ...[
            _Section('Updates'),
            const UpdateTiles(),
          ],
          // Play-Store-Variante: nur ein Hinweis, sobald es etwas Neues gibt.
          ListenableBuilder(
            listenable: StoreUpdateService.instance,
            builder: (context, _) => StoreUpdateService.instance.available
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Section('Updates'),
                      const StoreUpdateTile(),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
          const _VersionInfo(),
        ],
      ),
    );
  }
}

/// Versionsnummer der App (aus der pubspec.yaml) am Ende der Einstellungen.
class _VersionInfo extends StatefulWidget {
  const _VersionInfo();

  @override
  State<_VersionInfo> createState() => _VersionInfoState();
}

class _VersionInfoState extends State<_VersionInfo> {
  late final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PackageInfo>(
      future: _info,
      builder: (context, snap) {
        final info = snap.data;
        final text = info == null
            ? ''
            : 'AnTaTime ${info.version}'
                '${info.buildNumber.isEmpty ? '' : ' (${info.buildNumber})'}';
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
          child: Center(
            child: SlothTapTrigger(
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Arbeitszeitmodelle (Wochen-/Tagesstunden, Arbeitstage) mit ihrem
/// Gültigkeitszeitraum; dazu ein Knopf für ein neues Modell ab einem Tag.
class _WorkTimeModels extends StatelessWidget {
  const _WorkTimeModels();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final models = state.data.settings.workTimeModels();
    final today = dayOf(DateTime.now());
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final m in models)
          ListTile(
            mouseCursor: clickCursor,
            leading: Icon(m.covers(today)
                ? Icons.work_history_outlined
                : m.from != null && m.from!.isAfter(today)
                    ? Icons.update
                    : Icons.history),
            title: Text(workTimeSummary(m.settings)),
            subtitle: Text('${workTimeRange(m)}\n'
                '${m.settings.manualDailyHours ? 'Tagesstunden je Tag festgelegt' : '${formatDuration(Duration(minutes: m.settings.dailyTargetMinutes))} h pro Arbeitstag'}'),
            isThreeLine: true,
            trailing: m.covers(today)
                ? Text('aktuell',
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: theme.colorScheme.primary))
                : m.from != null && m.from!.isAfter(today)
                    ? Text('geplant',
                        style: theme.textTheme.labelMedium
                            ?.copyWith(color: theme.colorScheme.tertiary))
                    : null,
            onTap: () => _showWorkTimeEditor(context, model: m),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Arbeitszeit ändern'),
              onPressed: () => _showWorkTimeEditor(context),
            ),
          ),
        ),
      ],
    );
  }
}

/// Kurzfassung eines Arbeitszeitmodells, z. B. „30 h · Mo–Do“.
String workTimeSummary(Settings s) =>
    '${formatHoursNumber(s.weeklyTargetMinutes / 60)} h · '
    '${formatWorkdaySet(s.workdays)}';

/// Gültigkeit eines Arbeitszeitmodells, z. B. „ab 01.03.2026“ oder „seit
/// Erfassungsbeginn bis 28.02.2026“.
String workTimeRange(WorkTimeModel m) =>
    '${m.from == null ? 'seit Erfassungsbeginn' : 'ab ${formatDateShort(m.from!)}'}'
    '${m.until == null ? '' : ' bis ${formatDateShort(m.until!)}'}';

/// Öffnet das Blatt für ein neues Arbeitszeitmodell oder zum Bearbeiten von
/// [model].
Future<void> _showWorkTimeEditor(BuildContext context, {WorkTimeModel? model}) {
  final state = context.read<AppState>();
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => ChangeNotifierProvider.value(
      value: state,
      child: _WorkTimeEditor(model: model),
    ),
  );
}

class _WorkTimeEditor extends StatefulWidget {
  const _WorkTimeEditor({this.model});

  /// Das bearbeitete Modell; `null` = neues Modell.
  final WorkTimeModel? model;

  @override
  State<_WorkTimeEditor> createState() => _WorkTimeEditorState();
}

class _WorkTimeEditorState extends State<_WorkTimeEditor> {
  late final Settings _draft;

  /// Gültig ab; `null` = seit Erfassungsbeginn.
  DateTime? _from;
  bool _saving = false;

  Settings get _settings => context.read<AppState>().data.settings;

  /// Das erste Modell gilt immer seit Erfassungsbeginn.
  bool get _fixedStart =>
      widget.model != null && widget.model!.from == null;

  @override
  void initState() {
    super.initState();
    final s = _settings;
    final today = dayOf(DateTime.now());
    final models = s.workTimeModels();
    final base = widget.model ??
        models.where((m) => m.covers(today)).firstOrNull ??
        models.last;
    _draft = Settings.fromJson(base.settings.toJson());
    _from = widget.model != null
        ? widget.model!.from
        : today.isAfter(s.startDate)
            ? today
            : null;
  }

  void _edit(void Function(Settings x) change) =>
      setState(() => change(_draft));

  Future<void> _pickFrom() async {
    final s = _settings;
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      helpText: 'Gültig ab',
      initialDate:
          _from != null && _from!.isAfter(s.startDate) ? _from! : s.startDate,
      firstDate: s.startDate,
      lastDate: DateTime(now.year + 3, 12, 31),
    );
    if (d == null) return;
    setState(() => _from = d.isAfter(s.startDate) ? dayOf(d) : null);
  }

  /// Das nächste spätere Modell (ohne das bearbeitete), bis zu dem dieses
  /// gilt.
  WorkTimeModel? get _next => _settings
      .workTimeModels()
      .where((m) =>
          m.from != null &&
          m.from != widget.model?.from &&
          (_from == null || m.from!.isAfter(_from!)))
      .firstOrNull;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await context
          .read<AppState>()
          .saveWorkTimeModel(_from, _draft.workTimeValues(), old: widget.model);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final state = context.read<AppState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Arbeitszeitmodell löschen?'),
        content: const Text('In diesem Zeitraum gilt dann wieder das '
            'vorige Arbeitszeitmodell.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Löschen')),
        ],
      ),
    );
    if (ok != true) return;
    await state.deleteWorkTimeModel(widget.model!.from!);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = _draft;
    final theme = Theme.of(context);
    final next = _next;
    final today = dayOf(DateTime.now());
    final past = _from == null || _from!.isBefore(today);
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              widget.model == null
                  ? 'Arbeitszeit ändern'
                  : 'Arbeitszeitmodell bearbeiten',
              style: theme.textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: TimeField(
              label: 'Gültig ab',
              value: _from == null
                  ? 'Erfassungsbeginn (${formatDateShort(_settings.startDate)})'
                  : formatDate(_from!),
              small: true,
              onTap: _fixedStart ? null : _pickFrom,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
            child: Text(
              [
                if (next != null)
                  'Gilt bis zum nächsten Modell ab ${formatDateShort(next.from!)}.'
                else
                  'Gilt bis auf Weiteres.',
                if (past)
                  'Das Stundenkonto wird ab diesem Tag neu berechnet.',
              ].join(' '),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
          ValueTile(
            leading: const Icon(Icons.date_range),
            title: const Text('Wochenstunden'),
            subtitle: Text(s.manualDailyHours
                ? 'Soll pro Woche'
                : 'Ändert die Tagesstunden entsprechend'),
            trailing: Text('${formatHoursNumber(s.weeklyHours)} h',
                style: theme.textTheme.titleMedium),
            onTap: () async {
              final v = await _askHours(context,
                  title: 'Wochenstunden',
                  hint: 'z. B. 40 oder 38:30',
                  initial: formatHoursNumber(s.weeklyHours));
              if (v != null) {
                if (!mounted) return;
                _edit((x) {
                  x.weeklyHours = v / 60;
                  if (x.workdays.isNotEmpty) {
                    x.dailyHours = x.weeklyHours / x.workdays.length;
                  }
                });
              }
            },
          ),
          ValueTile(
            leading: const Icon(Icons.today),
            title: const Text('Tagesstunden'),
            subtitle: Text(s.manualDailyHours
                ? 'Wird je Arbeitstag festgelegt'
                : 'Soll pro Arbeitstag'),
            enabled: !s.manualDailyHours,
            trailing: s.manualDailyHours
                ? null
                : Text(
                    '${formatDuration(Duration(minutes: s.dailyTargetMinutes))} h',
                    style: theme.textTheme.titleMedium),
            onTap: () async {
              final v = await _askHours(context,
                  title: 'Tagesstunden',
                  hint: 'z. B. 8 oder 7:42',
                  initial:
                      formatDuration(Duration(minutes: s.dailyTargetMinutes)));
              if (v != null) {
                if (!mounted) return;
                _edit((x) {
                  x.dailyHours = v / 60;
                  x.weeklyHours = x.dailyHours * x.workdays.length;
                });
              }
            },
          ),
          SettingSwitchTile(
            secondary: const Icon(Icons.tune),
            title: const Text('Tagesstunden je Tag festlegen'),
            subtitle: const Text('Für jeden Arbeitstag eine eigene Soll-Zeit'),
            value: s.manualDailyHours,
            onChanged: (v) => _edit((x) {
              x.manualDailyHours = v;
              if (v) {
                // Noch nicht festgelegte Tage starten mit den Tagesstunden.
                for (final wd in x.workdays) {
                  x.dailyMinutes.putIfAbsent(wd, () => x.dailyTargetMinutes);
                }
              }
            }),
          ),
          if (s.manualDailyHours) ...[
            for (final wd in s.workdays.toList()..sort())
              ValueTile(
                contentPadding: const EdgeInsets.only(left: 72, right: 16),
                dense: true,
                title: Text(_weekdayLong[wd - 1]),
                trailing: Text(
                    '${formatDuration(Duration(minutes: s.targetMinutesOn(wd)))} h',
                    style: theme.textTheme.titleMedium),
                onTap: () async {
                  final v = await _askHours(context,
                      title: 'Tagesstunden ${_weekdayLong[wd - 1]}',
                      hint: 'z. B. 8 oder 7:42',
                      initial: formatDuration(
                          Duration(minutes: s.targetMinutesOn(wd))));
                  if (v != null) {
                    if (!mounted) return;
                    _edit((x) => x.dailyMinutes[wd] = v);
                  }
                },
              ),
            if (s.dailyMinutesMismatch)
              _DailyMinutesWarning(s,
                  onFix: () => _edit(
                      (x) => x.weeklyHours = x.weeklyTargetMinutes / 60)),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('Arbeitstage', style: theme.textTheme.bodyLarge),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var wd = 1; wd <= 7; wd++)
                  FilterChip(
                    mouseCursor: clickCursor,
                    label: Text(weekdayShort[wd - 1]),
                    selected: s.workdays.contains(wd),
                    onSelected: (sel) => _edit((x) {
                      if (sel) {
                        x.workdays.add(wd);
                      } else {
                        x.workdays.remove(wd);
                      }
                      if (x.manualDailyHours) {
                        // Wochenstunden bleiben; passt die Summe nicht mehr,
                        // wird gewarnt.
                        if (sel) {
                          x.dailyMinutes
                              .putIfAbsent(wd, () => x.dailyTargetMinutes);
                        }
                        return;
                      }
                      // Tagesstunden bleiben, Wochenstunden passen sich an.
                      x.weeklyHours = x.dailyHours * x.workdays.length;
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (widget.model != null && !_fixedStart)
                  TextButton.icon(
                    onPressed: _saving ? null : _delete,
                    style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.error),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Löschen'),
                  )
                else
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Abbrechen')),
                FilledButton(
                    onPressed: _saving ? null : _save,
                    child: const Text('Speichern')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _weekdayLong = [
  'Montag',
  'Dienstag',
  'Mittwoch',
  'Donnerstag',
  'Freitag',
  'Samstag',
  'Sonntag',
];

/// Warnung, wenn die je Tag festgelegten Stunden nicht die Wochenstunden
/// ergeben – mit Knopf, die Wochenstunden an die Summe anzupassen.
class _DailyMinutesWarning extends StatelessWidget {
  const _DailyMinutesWarning(this.s, {required this.onFix});
  final Settings s;

  /// Setzt die Wochenstunden auf die Summe der Tagesstunden.
  final VoidCallback onFix;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sum = Duration(minutes: s.weeklyTargetMinutes);
    final weekly = Duration(minutes: (s.weeklyHours * 60).round());
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded,
                    color: scheme.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Die Tagesstunden ergeben zusammen '
                    '${formatDuration(sum)} h, die Wochenstunden betragen '
                    '${formatDuration(weekly)} h. Das Stundenkonto rechnet '
                    'mit den Tagesstunden.',
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              ],
            ),
            TextButton(
              onPressed: onFix,
              child: Text('Wochenstunden auf ${formatDuration(sum)} h setzen'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
        child: Text(title,
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}

/// Erklärt am Beispiel einer Abendstunde an einem Feiertag, wie die beiden
/// Faktoren zusammenwirken.
String _stackExample(Settings s) {
  final a = s.absenceWorkFactor, l = s.lateWorkFactor;
  final combined = s.stackWorkFactors ? a + l - 1 : (a > l ? a : l);
  return 'Abends an Abwesenheits- und freien Tagen: '
      '${s.stackWorkFactors ? 'Zuschläge addieren sich' : 'nur der höhere Faktor zählt'}'
      ' – eine Stunde zählt ${formatFactor(combined)} h';
}

/// Uhrzeit für die Start-Erinnerung wählen (Minuten nach Mitternacht).
Future<int?> _pickReminderTime(BuildContext context, int initial) =>
    _pickTime(context, initial, 'Erinnerung um');

/// Uhrzeit wählen (Minuten nach Mitternacht).
Future<int?> _pickTime(BuildContext context, int initial, String help) async {
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
    helpText: help,
  );
  return t == null ? null : t.hour * 60 + t.minute;
}

/// Fragt den Faktor für Arbeit an Abwesenheitstagen bzw. – mit
/// [lateWork] – für Arbeit am Abend ab.
Future<double?> _askFactor(BuildContext context, double initial,
    {bool lateWork = false}) {
  String? error;
  return showDialog<double>(
    context: context,
    builder: (c) => _WithController(
      initial: formatFactor(initial),
      builder: (controller) => StatefulBuilder(
      builder: (c, setState) {
        void submit() {
          final v = parseFactor(controller.text);
          if (v == null) {
            setState(() => error = 'Zahl zwischen 0 und 10, z. B. 1,5');
            return;
          }
          Navigator.pop(c, v);
        }

        return AlertDialog(
          title: const Text('Faktor'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(lateWork
                  ? 'Jede Stunde Arbeit ab der eingestellten Uhrzeit zählt '
                      'so oft ins Stundenkonto (Pausen nicht). '
                      '2 = doppelt, 1 = einfach.'
                  : 'Wird an einem Feiertag, im Urlaub, bei anderer '
                      'Abwesenheit oder an einem freien Tag (z. B. am '
                      'Wochenende) gearbeitet, zählt jede Stunde so oft ins '
                      'Stundenkonto (Pausen nicht). 2 = doppelt, 1 = einfach.'),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  hintText: 'z. B. 1,5',
                  prefixText: '× ',
                  errorText: error,
                ),
                onSubmitted: (_) => submit(),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Abbrechen')),
            FilledButton(onPressed: submit, child: const Text('OK')),
          ],
        );
      },
    ),
    ),
  );
}

Future<TrayIconStyle?> _pickTrayIconStyle(
    BuildContext context, TrayIconStyle current) {
  return showDialog<TrayIconStyle>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('Symbol im Infobereich'),
      children: [
        RadioGroup<TrayIconStyle>(
          groupValue: current,
          onChanged: (v) => Navigator.pop(c, v),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final style in TrayIconStyle.values)
                RadioListTile<TrayIconStyle>(
                  value: style,
                  title: Align(
                    alignment: Alignment.centerLeft,
                    child: _TrayIconPreview(style),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Vorschau des Tray-Symbols in [style] auf einer passenden Leiste
/// (einfarbig hell auf dunkel, einfarbig dunkel auf hell), laufend und
/// pausiert.
class _TrayIconPreview extends StatelessWidget {
  const _TrayIconPreview(this.style);

  final TrayIconStyle style;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = switch (style) {
      TrayIconStyle.color => scheme.surfaceContainerHighest,
      TrayIconStyle.light => const Color(0xFF2B2B2B),
      TrayIconStyle.dark => const Color(0xFFE8E8E8),
    };
    Widget icon(String name) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Image.asset('assets/tray/$name${style.suffix}.png',
              width: 22, height: 22, filterQuality: FilterQuality.medium),
        );
    return Semantics(
      label: style.label,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [icon('running'), icon('paused')],
          ),
        ),
      ),
    );
  }
}

/// Ergebnis der Bundesland-Auswahl (`state == null` = keine Feiertage).
class _FederalStateChoice {
  const _FederalStateChoice(this.state);
  final FederalState? state;
}

Future<_FederalStateChoice?> _pickFederalState(
    BuildContext context, FederalState? current,
    {String title = 'Bundesland', String none = 'Keins (keine Feiertage)'}) {
  return showDialog<_FederalStateChoice>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text(title),
      children: [
        RadioGroup<FederalState?>(
          groupValue: current,
          onChanged: (v) => Navigator.pop(c, _FederalStateChoice(v)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RadioListTile<FederalState?>(
                value: null,
                title: Text(none),
              ),
              for (final fs in FederalState.values)
                RadioListTile<FederalState?>(
                  value: fs,
                  title: Text(fs.label),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Fragt einen Stundenwert ab (Format „8“, „7:30“, „7,5“). Ergebnis in Minuten.
Future<int?> _askHours(
  BuildContext context, {
  required String title,
  required String hint,
  required String initial,
  bool allowNegative = false,
}) {
  String? error;
  return showDialog<int>(
    context: context,
    builder: (c) => _WithController(
      initial: initial,
      builder: (controller) => StatefulBuilder(
      builder: (c, setState) {
        void submit() {
          final v = parseHoursToMinutes(controller.text);
          if (v == null || (!allowNegative && v < 0)) {
            setState(() => error = 'Ungültiger Wert');
            return;
          }
          Navigator.pop(c, v);
        }

        return AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.numberWithOptions(
                signed: allowNegative, decimal: true),
            decoration: InputDecoration(
              hintText: hint,
              suffixText: 'h',
              errorText: error,
            ),
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Abbrechen')),
            FilledButton(onPressed: submit, child: const Text('OK')),
          ],
        );
      },
    ),
    ),
  );
}

/// Fragt einen Zeitraum (Von/Bis, Minuten nach Mitternacht) ab.
Future<(int, int)?> _pickPeriod(
  BuildContext context,
  int from,
  int until, {
  String title = 'Zeitraum der Pause',
  String hint =
      'Erinnert wird nur, wenn die Pause in diesem Zeitraum beginnt.',
}) {
  return showDialog<(int, int)>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) {
        final valid = from <= until;
        Widget time(String label, int value, void Function(int) set) =>
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              trailing: OutlinedButton(
                onPressed: () async {
                  final m = await _pickTime(c, value, label);
                  if (m != null) setState(() => set(m));
                },
                child: Text('${formatMinutesOfDay(value)} Uhr'),
              ),
            );
        return AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(hint),
              const SizedBox(height: 8),
              time('Von', from, (m) => from = m),
              time('Bis', until, (m) => until = m),
              if (!valid)
                Text('„Bis“ darf nicht vor „Von“ liegen',
                    style: TextStyle(color: Theme.of(c).colorScheme.error)),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Abbrechen')),
            FilledButton(
                onPressed: valid ? () => Navigator.pop(c, (from, until)) : null,
                child: const Text('OK')),
          ],
        );
      },
    ),
  );
}

/// Fragt eine Pausenlänge in Minuten ab.
Future<int?> _askMinutes(BuildContext context, int initial,
    {String title = 'Länge der Pause'}) {
  String? error;
  return showDialog<int>(
    context: context,
    builder: (c) => _WithController(
      initial: '$initial',
      builder: (controller) => StatefulBuilder(
      builder: (c, setState) {
        void submit() {
          final v = int.tryParse(controller.text.trim());
          if (v == null || v < 1 || v > 8 * 60) {
            setState(() => error = 'Ganze Minuten zwischen 1 und 480');
            return;
          }
          Navigator.pop(c, v);
        }

        return AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              hintText: 'z. B. 30',
              suffixText: 'min',
              errorText: error,
            ),
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Abbrechen')),
            FilledButton(onPressed: submit, child: const Text('OK')),
          ],
        );
      },
    ),
    ),
  );
}

/// Hält den [TextEditingController] eines Dialogs und gibt ihn frei, wenn
/// der Dialog wirklich geschlossen ist – nicht schon, wenn `showDialog`
/// zurückkehrt (während der Schließ-Animation hängt das Textfeld noch daran).
class _WithController extends StatefulWidget {
  const _WithController({required this.initial, required this.builder});

  final String initial;
  final Widget Function(TextEditingController controller) builder;

  @override
  State<_WithController> createState() => _WithControllerState();
}

class _WithControllerState extends State<_WithController> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller);
}

/// Heiligabend bzw. Silvester: kein, halber oder ganzer Feiertag.
class _DayOffTile extends StatelessWidget {
  const _DayOffTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final DayOff value;
  final ValueChanged<DayOff> onChanged;

  static const _hints = {
    DayOff.none: 'Normaler Arbeitstag',
    DayOff.half: 'Halber Feiertag: halbes Soll, Urlaub zählt halb',
    DayOff.full: 'Ganz frei, kein Urlaub nötig',
  };

  @override
  Widget build(BuildContext context) => ValueTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(_hints[value]!),
        trailing: SegmentedButton<DayOff>(
          showSelectedIcon: false,
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          segments: [
            for (final v in DayOff.values)
              ButtonSegment(
                  value: v, label: Text(v.label), tooltip: _hints[v]),
          ],
          selected: {value},
          onSelectionChanged: (v) => onChanged(v.first),
        ),
      );
}

/// Hell, dunkel oder wie das System (nur dieses Gerät).
class _ThemeModeTile extends StatelessWidget {
  const _ThemeModeTile({required this.value, required this.onChanged});

  final ThemeMode value;
  final ValueChanged<ThemeMode> onChanged;

  static const _labels = {
    ThemeMode.system: 'System',
    ThemeMode.light: 'Hell',
    ThemeMode.dark: 'Dunkel',
  };

  static const _icons = {
    ThemeMode.system: Icons.brightness_auto_outlined,
    ThemeMode.light: Icons.light_mode_outlined,
    ThemeMode.dark: Icons.dark_mode_outlined,
  };

  @override
  Widget build(BuildContext context) => ValueTile(
        leading: Icon(_icons[value]),
        title: const Text('Farbschema'),
        subtitle: Text(value == ThemeMode.system
            ? 'Wie im System eingestellt'
            : 'Nur auf diesem Gerät'),
        trailing: SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          segments: [
            for (final m in ThemeMode.values)
              ButtonSegment(value: m, label: Text(_labels[m]!)),
          ],
          selected: {value},
          onSelectionChanged: (v) => onChanged(v.first),
        ),
      );
}
