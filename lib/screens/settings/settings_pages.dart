import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../absence_calendar.dart';
import '../../app_state.dart';
import '../../click_cursor.dart';
import '../../desktop/autostart.dart';
import '../../desktop/desktop_notifications.dart';
import '../../format.dart';
import '../../models.dart';
import '../../notification_service.dart';
import '../../presence.dart';
import '../../school_holidays.dart';
import '../../tray_icon_style.dart';
import '../../tray_service.dart';
import '../../update/store_update.dart';
import '../../update/update_service.dart';
import '../../widgets/absence_calendar_tile.dart';
import '../../widgets/autostart_tile.dart';
import '../../widgets/auto_backup_tile.dart';
import '../../widgets/backup_tiles.dart';
import '../../widgets/presence_tiles.dart';
import '../../widgets/reset_tile.dart';
import '../../widgets/sloth_drop.dart';
import '../../widgets/store_update_tile.dart';
import '../../widgets/sync_tiles.dart';
import '../../widgets/update_tiles.dart';
import '../../widgets/value_tile.dart';
import 'settings_common.dart';

/// Hinweis oben auf Seiten mit Einstellungen, die nicht synchronisiert
/// werden.
const deviceOnlyIntro =
    'Gilt nur auf diesem Gerät und wird nicht synchronisiert.';

/// Hinweis oben auf Seiten mit Einstellungen, die alle Geräte teilen – nur
/// bei eingerichteter Synchronisation.
String? syncedIntro(AppState state) => state.sync.enabled
    ? 'Gilt auf allen synchronisierten Geräten.'
    : null;

/// Zeitraum wie „12:00–13:00 Uhr“.
String formatPeriod(int from, int until) =>
    '${formatMinutesOfDay(from)}–${formatMinutesOfDay(until)} Uhr';

// ---------------------------------------------------------------------------
// Zuschläge

/// Einstellungen → Zuschläge: Faktoren für Arbeit an Abwesenheits- und
/// freien Tagen sowie am Abend.
class BonusSettingsPage extends StatelessWidget {
  const BonusSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = state.data.settings;
    final theme = Theme.of(context);

    Future<void> editLateWork({required int minutes, required double factor}) async {
      final r = await showSettingsForm(
        context,
        title: 'Arbeit am Abend',
        text: 'Jede Stunde Arbeit ab dieser Uhrzeit zählt so oft ins '
            'Stundenkonto (Pausen nicht). 2 = doppelt, 1 = einfach.',
        items: [TimeItem('Ab', minutes), factorItem(factor)],
      );
      if (r == null || !context.mounted) return;
      await changeSettings(context, (x) {
        x.lateWorkMinutes = r[0] as int;
        x.lateWorkFactor = r[1] as double;
      });
    }

    return SettingsPage(
      title: 'Zuschläge',
      intro: syncedIntro(state),
      footer: const [
        'Faktoren gelten nur für die Arbeitszeit, nicht für Pausen. Bei '
            'Krankheit an einem Arbeitstag gilt immer Faktor 1.',
      ],
      children: [
        ValueTile(
          leading: const Icon(Icons.more_time),
          title: const Text('An Abwesenheits- und freien Tagen'),
          subtitle: const Text('Feiertage, Urlaub, Wochenende …'),
          trailing: Text('× ${formatFactor(s.absenceWorkFactor)}',
              style: theme.textTheme.titleMedium),
          onTap: () async {
            final v = await askFactor(context, s.absenceWorkFactor,
                text: 'Wird an einem Feiertag, im Urlaub, bei anderer '
                    'Abwesenheit oder an einem freien Tag (z. B. am '
                    'Wochenende) gearbeitet, zählt jede Stunde so oft ins '
                    'Stundenkonto (Pausen nicht). 2 = doppelt, 1 = einfach.');
            if (v != null && context.mounted) {
              await changeSettings(context, (x) => x.absenceWorkFactor = v);
            }
          },
        ),
        SettingSwitchTile(
          secondary: const Icon(Icons.nightlight_outlined),
          title: const Text('Am Abend'),
          subtitle: Text(s.lateWorkMinutes == null
              ? 'Ab einer Uhrzeit mehrfach zählen'
              : 'Ab ${formatMinutesOfDay(s.lateWorkMinutes!)} Uhr '
                  '× ${formatFactor(s.lateWorkFactor)}'),
          value: s.lateWorkMinutes != null,
          onTap: () => editLateWork(
              minutes: s.lateWorkMinutes!, factor: s.lateWorkFactor),
          onChanged: (v) => v
              ? editLateWork(
                  minutes: 20 * 60,
                  factor: s.lateWorkFactor == 1 ? 1.5 : s.lateWorkFactor)
              : changeSettings(context, (x) => x.lateWorkMinutes = null),
        ),
        if (s.absenceWorkFactor > 1 &&
            s.lateWorkMinutes != null &&
            s.lateWorkFactor > 1)
          SettingSwitchTile(
            secondary: const Icon(Icons.add_circle_outline),
            title: const Text('Faktoren addieren'),
            subtitle: Text(_stackExample(s)),
            value: s.stackWorkFactors,
            onChanged: (v) =>
                changeSettings(context, (x) => x.stackWorkFactors = v),
          ),
      ],
    );
  }
}

/// Kurzfassung der Zuschläge für die Übersicht, z. B. „× 1,5 an freien
/// Tagen · ab 20:00 × 2“.
String bonusSummary(Settings s) {
  final parts = [
    if (s.absenceWorkFactor != 1)
      '× ${formatFactor(s.absenceWorkFactor)} an freien Tagen',
    if (s.lateWorkMinutes != null)
      'ab ${formatMinutesOfDay(s.lateWorkMinutes!)} '
          '× ${formatFactor(s.lateWorkFactor)}',
  ];
  return parts.isEmpty ? 'Keine' : parts.join(' · ');
}

// ---------------------------------------------------------------------------
// Arbeitszeitgesetz

/// Einstellungen → Arbeitszeitgesetz: Hinweise und Abzug fehlender Pausen.
class LabourLawSettingsPage extends StatelessWidget {
  const LabourLawSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = state.data.settings;
    Widget chip(String label, String tooltip, bool value,
            void Function(Settings x, bool v) set) =>
        FilterChip(
          mouseCursor: clickCursor,
          label: Text(label),
          tooltip: tooltip,
          selected: value,
          onSelected: (v) => changeSettings(context, (x) => set(x, v)),
        );
    return SettingsPage(
      title: 'Arbeitszeitgesetz',
      intro: syncedIntro(state),
      footer: const [
        '§ 3: höchstens 10 Stunden Arbeitszeit am Tag. '
            '§ 4: 30 Minuten Pause nach 6 Stunden, 45 Minuten nach 9 Stunden '
            '(je mindestens 15 Minuten am Stück). '
            '§ 5: mindestens 11 Stunden Ruhezeit seit dem letzten Feierabend.',
        'Beim Abziehen wird nur so viel Pause abgezogen wie nötig. Die '
            'automatische Pause zählt dabei mit, nichts wird doppelt '
            'abgezogen.',
      ],
      children: [
        SettingSwitchTile(
          secondary: const Icon(Icons.gavel_outlined),
          title: const Text('Hinweise nach Arbeitszeitgesetz'),
          subtitle: const Text('Zu lange Tage, kurze Ruhezeit, fehlende Pausen'),
          value: s.labourLaw,
          onChanged: (v) => changeSettings(context, (x) => x.labourLaw = v),
        ),
        if (s.labourLaw) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                chip('§ 3 Mehr als 10 h', 'Mehr als 10 Stunden am Tag',
                    s.labourLawMaxDay, (x, v) => x.labourLawMaxDay = v),
                chip('§ 4 Fehlende Pause', 'Fehlende Pause',
                    s.labourLawBreaks, (x, v) => x.labourLawBreaks = v),
                chip('§ 5 Ruhezeit unter 11 h', 'Ruhezeit unter 11 Stunden',
                    s.labourLawRest, (x, v) => x.labourLawRest = v),
              ],
            ),
          ),
          SettingSwitchTile(
            secondary: const Icon(Icons.content_cut),
            title: const Text('Fehlende Pause abziehen'),
            subtitle: const Text('Nach § 4 von der Arbeitszeit'),
            value: s.labourLawDeductBreaks,
            onChanged: (v) =>
                changeSettings(context, (x) => x.labourLawDeductBreaks = v),
          ),
        ],
      ],
    );
  }
}

String labourLawSummary(Settings s) => !s.labourLaw
    ? 'Aus'
    : s.labourLawDeductBreaks
        ? 'Hinweise an · fehlende Pause wird abgezogen'
        : 'Hinweise an';

// ---------------------------------------------------------------------------
// Feiertage & Ferien

/// Einstellungen → Feiertage & Ferien.
class HolidaySettingsPage extends StatelessWidget {
  const HolidaySettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = state.data.settings;
    final theme = Theme.of(context);
    return SettingsPage(
      title: 'Feiertage & Ferien',
      intro: syncedIntro(state),
      footer: const [
        'Feiertage zählen an Arbeitstagen wie ein voll gearbeiteter Tag. '
            'Schulferien erscheinen nur im Kalender der Abwesenheiten und '
            'wirken nicht aufs Stundenkonto.',
      ],
      children: [
        ValueTile(
          leading: const Icon(Icons.celebration_outlined),
          title: const Text('Bundesland'),
          subtitle: const Text('Für die gesetzlichen Feiertage'),
          trailing: Text(s.federalState?.label ?? 'Keins',
              style: theme.textTheme.titleMedium),
          onTap: () async {
            final v = await pickFederalState(context, s.federalState);
            if (v != null && context.mounted) {
              await changeSettings(context, (x) => x.federalState = v.state);
            }
          },
        ),
        ValueTile(
          leading: const Icon(Icons.school_outlined),
          title: const Text('Schulferien'),
          subtitle: Text(s.schoolHolidayState == null
              ? 'Im Kalender anzeigen'
              : 'Hinterlegt bis '
                  '${schoolHolidaysKnownUntil(s.schoolHolidayState!) ?? '–'}'),
          trailing: Text(s.schoolHolidayState?.label ?? 'Aus',
              style: theme.textTheme.titleMedium),
          onTap: () async {
            final v = await pickFederalState(context, s.schoolHolidayState,
                title: 'Schulferien', none: 'Aus (keine Schulferien)');
            if (v != null && context.mounted) {
              await changeSettings(
                  context, (x) => x.schoolHolidayState = v.state);
            }
          },
        ),
        _DayOffTile(
          icon: Icons.park_outlined,
          title: 'Heiligabend',
          value: s.christmasEve,
          onChanged: (v) => changeSettings(context, (x) => x.christmasEve = v),
        ),
        _DayOffTile(
          icon: Icons.nightlife_outlined,
          title: 'Silvester',
          value: s.newYearsEve,
          onChanged: (v) => changeSettings(context, (x) => x.newYearsEve = v),
        ),
      ],
    );
  }
}

String holidaySummary(Settings s) => [
      s.federalState?.label ?? 'Kein Bundesland',
      if (s.schoolHolidayState != null) 'Schulferien',
    ].join(' · ');

// ---------------------------------------------------------------------------
// Benachrichtigungen & Erinnerungen

/// Gibt es auf diesem Gerät Benachrichtigungen?
bool get notificationsSupported =>
    NotificationService.instance.supported || DesktopNotifications.supported;

/// Einstellungen → Benachrichtigungen & Erinnerungen (nur dieses Gerät).
class NotificationSettingsPage extends StatelessWidget {
  const NotificationSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = state.data.settings;
    final mobile = NotificationService.instance.supported;

    Future<void> editNotificationPeriod() async {
      final r = await pickPeriod(context, s.notificationFrom, s.notificationUntil,
          title: 'Zeitraum der Benachrichtigung',
          hint: 'An Arbeitstagen erscheint die Benachrichtigung in diesem '
              'Zeitraum auch ohne laufende Arbeitszeit (nicht an Feiertagen '
              'und bei Abwesenheit).');
      if (r == null || !context.mounted) return;
      await changeSettings(context, (x) {
        x.notificationFrom = r.$1;
        x.notificationUntil = r.$2;
      });
    }

    Future<void> editReminder(int initial) async {
      final m = await pickTime(context, initial, 'Erinnerung um');
      if (m != null && context.mounted) {
        await changeSettings(context, (x) => x.reminderMinutes = m);
      }
    }

    Future<bool> editBreakReminder() async {
      final r = await showSettingsForm(
        context,
        title: 'Erinnerung am Ende der Pause',
        text: 'Erinnert wird nur, wenn die Pause in diesem Zeitraum beginnt.',
        items: [
          TimeItem('Von', s.breakReminderFrom),
          TimeItem('Bis', s.breakReminderUntil),
          minutesItem('Erinnern nach', s.breakReminderLength),
        ],
        check: periodCheck(0, 1),
      );
      if (r == null || !context.mounted) return false;
      await changeSettings(context, (x) {
        x.breakReminderFrom = r[0] as int;
        x.breakReminderUntil = r[1] as int;
        x.breakReminderLength = r[2] as int;
        x.breakReminder = true;
      });
      return true;
    }

    Future<void> editForgotten() async {
      final r = await showSettingsForm(
        context,
        title: 'Vergessener Feierabend',
        text: 'Läuft die Zeit so lange, fragt die App nach – frühestens eine '
            'Stunde nach den Tagesstunden. Pausen zählen nicht mit.',
        items: [
          NumberItem(
            'Nachfragen nach',
            initial: formatDuration(
                Duration(minutes: s.forgottenReminderMinutes)),
            parse: (t) => switch (parseHoursToMinutes(t)) {
              final v? when v >= 60 && v <= 24 * 60 => v,
              _ => null,
            },
            error: 'Zwischen 1 und 24 Stunden',
            hint: 'z. B. 10',
            suffix: 'h',
            decimal: true,
          ),
        ],
      );
      if (r == null || !context.mounted) return;
      await changeSettings(
          context, (x) => x.forgottenReminderMinutes = r[0] as int);
    }

    return SettingsPage(
      title: 'Benachrichtigungen',
      intro: deviceOnlyIntro,
      footer: const [
        'Erinnerungen zum Start und bei Erreichen der Tagesstunden kommen '
            'nur an Arbeitstagen – nicht an Feiertagen und bei Abwesenheit. '
            'Feiertage und Abwesenheiten verringern das Soll der Woche '
            '(Montag bis Sonntag).',
      ],
      children: [
        if (mobile) ...[
          SettingSwitchTile(
            secondary: const Icon(Icons.notifications_outlined),
            title: const Text('Start/Pause in der Benachrichtigung'),
            subtitle: Text(s.showNotification
                ? 'Solange die Zeit läuft, an Arbeitstagen auch '
                    '${formatPeriod(s.notificationFrom, s.notificationUntil)}'
                : 'Arbeitszeit im Benachrichtigungsbereich steuern'),
            value: s.showNotification,
            onTap: editNotificationPeriod,
            onChanged: (v) =>
                changeSettings(context, (x) => x.showNotification = v),
          ),
          if (s.showNotification &&
              defaultTargetPlatform == TargetPlatform.android)
            SettingSwitchTile(
              secondary: const Icon(Icons.autorenew),
              title: const Text('Animiertes Symbol'),
              subtitle: const Text('Dreht sich, solange die Zeit läuft – '
                  'kostet spürbar Akku'),
              value: state.animatedStatusIcon,
              onChanged: state.setAnimatedStatusIcon,
            ),
        ],
        const SettingsSection('Erinnerungen'),
        if (mobile)
          SettingSwitchTile(
            secondary: const Icon(Icons.alarm),
            title: const Text('Zum Start'),
            subtitle: Text(s.reminderMinutes == null
                ? 'Falls die Zeiterfassung noch nicht läuft'
                : 'Um ${formatMinutesOfDay(s.reminderMinutes!)} Uhr, falls '
                    'noch nicht gestartet'),
            value: s.reminderMinutes != null,
            onTap: () => editReminder(s.reminderMinutes!),
            onChanged: (v) => v
                ? editReminder(9 * 60)
                : changeSettings(context, (x) => x.reminderMinutes = null),
          ),
        SettingSwitchTile(
          secondary: const Icon(Icons.notifications_active_outlined),
          title: const Text('Am Ende der Pause'),
          subtitle: Text(s.breakReminder
              ? 'Pause ab '
                  '${formatPeriod(s.breakReminderFrom, s.breakReminderUntil)} '
                  '· nach ${s.breakReminderLength} min'
              : 'Mit Knopf zum Weiterarbeiten'),
          value: s.breakReminder,
          onTap: editBreakReminder,
          onChanged: (v) async {
            if (!v) {
              await changeSettings(context, (x) => x.breakReminder = false);
              return;
            }
            if (await editBreakReminder()) {
              await DesktopNotifications.instance.requestPermission();
            }
          },
        ),
        SettingSwitchTile(
          secondary: const Icon(Icons.flag_outlined),
          title: const Text('Bei Erreichen der Tagesstunden'),
          subtitle: Text(s.manualDailyHours
              ? 'Bei den für den Tag festgelegten Stunden'
              : 'Nach '
                  '${formatDuration(Duration(minutes: s.dailyTargetMinutes))} h, '
                  'mit „Feierabend“'),
          value: s.targetReminder,
          onChanged: (v) async {
            await changeSettings(context, (x) => x.targetReminder = v);
            if (v) await DesktopNotifications.instance.requestPermission();
          },
        ),
        SettingSwitchTile(
          secondary: const Icon(Icons.sports_score_outlined),
          title: const Text('Bei Erreichen der Wochenstunden'),
          subtitle: const Text('Sobald das Soll der Woche gearbeitet ist'),
          value: s.weekTargetReminder,
          onChanged: (v) async {
            await changeSettings(context, (x) => x.weekTargetReminder = v);
            if (v) await DesktopNotifications.instance.requestPermission();
          },
        ),
        SettingSwitchTile(
          secondary: const Icon(Icons.running_with_errors),
          title: const Text('Vergessener Feierabend'),
          subtitle: Text(s.forgottenReminder
              ? 'Fragt nach '
                  '${formatDuration(Duration(minutes: s.forgottenReminderMinutes))} h '
                  'und schlägt eine Endzeit vor'
              : 'Nachfragen, wenn die Zeit ungewöhnlich lange läuft'),
          value: s.forgottenReminder,
          onTap: editForgotten,
          onChanged: (v) async {
            await changeSettings(context, (x) => x.forgottenReminder = v);
            if (!v) return;
            await NotificationService.instance.requestPermission();
            await DesktopNotifications.instance.requestPermission();
          },
        ),
      ],
    );
  }
}

String notificationSummary(Settings s) {
  final reminders = [
    if (NotificationService.instance.supported && s.reminderMinutes != null)
      true,
    if (s.breakReminder) true,
    if (s.targetReminder) true,
    if (s.weekTargetReminder) true,
    if (s.forgottenReminder) true,
  ].length;
  return [
    if (NotificationService.instance.supported)
      s.showNotification ? 'Start/Pause an' : 'Start/Pause aus',
    switch (reminders) {
      0 => 'keine Erinnerung',
      1 => '1 Erinnerung',
      final n => '$n Erinnerungen',
    },
  ].join(' · ');
}

// ---------------------------------------------------------------------------
// Automatik

/// Einstellungen → Automatik: automatische Pause, Arbeitsort, Kalender und
/// Programmstart (nur dieses Gerät).
class AutomationSettingsPage extends StatelessWidget {
  const AutomationSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = state.data.settings;

    Future<bool> editAutoBreak() async {
      final r = await showSettingsForm(
        context,
        title: 'Automatische Pause',
        text: 'Läuft die Arbeitszeit zu dieser Uhrzeit, wird sie pausiert '
            'und danach automatisch fortgesetzt.',
        items: [
          TimeItem('Beginn', s.autoBreakMinutes),
          minutesItem('Länge', s.autoBreakLength),
        ],
      );
      if (r == null || !context.mounted) return false;
      await changeSettings(context, (x) {
        x.autoBreakMinutes = r[0] as int;
        x.autoBreakLength = r[1] as int;
        x.autoBreak = true;
      });
      return true;
    }

    final presence = PresenceService.instance;
    return SettingsPage(
      title: 'Automatik',
      intro: deviceOnlyIntro,
      children: [
        SettingSwitchTile(
          secondary: const Icon(Icons.free_breakfast_outlined),
          title: const Text('Automatische Pause'),
          subtitle: Text(s.autoBreak
              ? 'Um ${formatMinutesOfDay(s.autoBreakMinutes)} Uhr für '
                  '${s.autoBreakLength} min'
              : 'Zu einer festen Uhrzeit pausieren und fortsetzen'),
          value: s.autoBreak,
          onTap: editAutoBreak,
          onChanged: (v) => v
              ? editAutoBreak()
              : changeSettings(context, (x) => x.autoBreak = false),
        ),
        if (presence.supported) ...[
          SettingsSection(presence.wifiSupported
              ? 'Arbeitsort und Arbeits-WLAN'
              : 'Arbeitsort'),
          const PresenceTiles(),
        ],
        if (AbsenceCalendarService.instance.supported) ...[
          const SettingsSection('Kalender'),
          const AbsenceCalendarTile(),
        ],
        if (Autostart.instance.supported) ...[
          const SettingsSection('Programmstart'),
          // Lädt seinen Stand selbst: nach dem Zurücksetzen neu aufbauen.
          AutostartTile(key: ValueKey(state.resets)),
        ],
      ],
    );
  }
}

String automationSummary(AppState state) {
  final s = state.data.settings;
  final active = [
    if (s.autoBreak) 'Pause ${formatMinutesOfDay(s.autoBreakMinutes)} Uhr',
    if (PresenceService.instance.supported && !state.presence.isEmpty)
      'Arbeitsort',
    if (state.absenceCalendar != null) 'Kalender',
  ];
  if (active.isNotEmpty) return active.join(' · ');
  final options = [
    'Automatische Pause',
    if (PresenceService.instance.supported) 'Arbeitsort',
    if (Autostart.instance.supported) 'Programmstart',
  ].join(', ');
  return 'Aus – $options';
}

// ---------------------------------------------------------------------------
// Darstellung

/// Einstellungen → Darstellung: Farbschema und Symbol im Infobereich (nur
/// dieses Gerät).
class AppearanceSettingsPage extends StatelessWidget {
  const AppearanceSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = state.data.settings;
    return SettingsPage(
      title: 'Darstellung',
      intro: deviceOnlyIntro,
      children: [
        _ThemeModeTile(value: state.themeMode, onChanged: state.setThemeMode),
        if (TrayService.supported) ...[
          const SettingsSection('Infobereich'),
          SettingSwitchTile(
            secondary: const Icon(Icons.schedule_outlined),
            title: const Text('Symbol im Infobereich (Tray)'),
            subtitle: const Text('Start/Pause über das Symbol; Schließen '
                'minimiert dorthin'),
            value: s.showNotification,
            onChanged: (v) =>
                changeSettings(context, (x) => x.showNotification = v),
          ),
          if (s.showNotification && TrayService.iconStyleSupported)
            ValueTile(
              leading: const Icon(Icons.palette_outlined),
              title: const Text('Darstellung des Symbols'),
              subtitle: const Text('Einfarbig passt zu hellen bzw. dunklen '
                  'Leisten'),
              trailing: _TrayIconPreview(state.trayIconStyle),
              onTap: () async {
                final v =
                    await _pickTrayIconStyle(context, state.trayIconStyle);
                if (v != null) await state.setTrayIconStyle(v);
              },
            ),
        ],
      ],
    );
  }
}

String appearanceSummary(AppState state) => [
      _ThemeModeTile._labels[state.themeMode] == 'System'
          ? 'Farben wie im System'
          : _ThemeModeTile._labels[state.themeMode]!,
      if (TrayService.supported && state.data.settings.showNotification)
        'Symbol im Infobereich',
    ].join(' · ');

// ---------------------------------------------------------------------------
// Synchronisation

/// Einstellungen → Synchronisation.
class SyncSettingsPage extends StatelessWidget {
  const SyncSettingsPage({super.key});

  @override
  Widget build(BuildContext context) => const SettingsPage(
        title: 'Synchronisation',
        footer: [
          'Ende-zu-Ende-verschlüsselt über einen AnTaTime-Server. '
              'Synchronisiert werden Arbeitszeiten, Abwesenheiten, Projekte '
              'und die Einstellungen unter „Für alle Geräte“ – nicht die '
              'Einstellungen unter „Dieses Gerät“.',
        ],
        children: [SyncTiles()],
      );
}

// ---------------------------------------------------------------------------
// Daten & Sicherung

/// Einstellungen → Daten & Sicherung.
class DataSettingsPage extends StatelessWidget {
  const DataSettingsPage({super.key});

  @override
  Widget build(BuildContext context) => SettingsPage(
        title: 'Daten & Sicherung',
        children: [
          const SettingsSection('Sicherung'),
          const BackupTiles(),
          const AutoBackupTile(),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            SettingSwitchTile(
              secondary: const Icon(Icons.cloud_upload_outlined),
              title: const Text('Im Google-Konto sichern'),
              subtitle: const Text('Alle Daten samt Arbeitsort und Sync-Code '
                  'kommen mit der Gerätesicherung von Android auf ein neues '
                  'Handy. Dafür muss sie im System eingeschaltet sein'),
              value: context.select((AppState s) => s.cloudBackup),
              onChanged: context.read<AppState>().setCloudBackup,
            ),
          const SettingsSection('Berichte'),
          ValueTile(
            leading: const Icon(Icons.ios_share),
            title: const Text('Bericht erstellen'),
            subtitle: const Text('CSV und PDF – auch im Verlauf oben rechts'),
            onTap: () => showReportsSheet(context),
          ),
          const SettingsSection('Zurücksetzen'),
          const ResetTile(),
        ],
      );
}

// ---------------------------------------------------------------------------
// Über AnTaTime

/// Gibt es ein Update (auch im Play Store)?
bool get updateAvailable =>
    UpdateService.instance.available != null ||
    StoreUpdateService.instance.available;

/// Einstellungen → Über AnTaTime: Updates, Version und Lizenzen.
class AboutSettingsPage extends StatelessWidget {
  const AboutSettingsPage({super.key});

  @override
  Widget build(BuildContext context) => SettingsPage(
        title: 'Über AnTaTime',
        children: [
          if (UpdateService.instance.supported) ...[
            const SettingsSection('Updates'),
            const UpdateTiles(),
          ],
          // Play-Store-Variante: nur ein Hinweis, sobald es etwas Neues gibt.
          ListenableBuilder(
            listenable: StoreUpdateService.instance,
            builder: (context, _) => StoreUpdateService.instance.available
                ? const Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingsSection('Updates'),
                      StoreUpdateTile(),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
          const SettingsSection('Info'),
          ValueTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Lizenzen'),
            subtitle: const Text('Verwendete Software und ihre Lizenzen'),
            onTap: () => showLicensePage(
                context: context, applicationName: 'AnTaTime'),
          ),
          const AppVersionInfo(),
        ],
      );
}

/// Versionsnummer der App (aus der pubspec.yaml) am Ende der Einstellungen.
class AppVersionInfo extends StatefulWidget {
  const AppVersionInfo({super.key});

  @override
  State<AppVersionInfo> createState() => _AppVersionInfoState();
}

class _AppVersionInfoState extends State<AppVersionInfo> {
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

/// Erklärt am Beispiel einer Abendstunde an einem Feiertag, wie die beiden
/// Faktoren zusammenwirken.
String _stackExample(Settings s) {
  final a = s.absenceWorkFactor, l = s.lateWorkFactor;
  final combined = s.stackWorkFactors ? a + l - 1 : (a > l ? a : l);
  return 'Abends an Abwesenheits- und freien Tagen: '
      '${s.stackWorkFactors ? 'Zuschläge addieren sich' : 'nur der höhere Faktor zählt'}'
      ' – eine Stunde zählt ${formatFactor(combined)} h';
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
