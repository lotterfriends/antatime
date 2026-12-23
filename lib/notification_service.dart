import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'balance.dart';
import 'forgotten_stop.dart';
import 'format.dart';
import 'free_day.dart';
import 'home_widget.dart';
import 'models.dart';
import 'presence_events.dart';
import 'project_budget.dart';
import 'reminder.dart';
import 'repository.dart';

const _notificationId = 1;
const _channelId = 'tracking';
/// Ältere Benachrichtigungen schalten um; neue sagen, was gemeint ist
/// ([_actionStart]/[_actionPause]) – der angezeigte Zustand kann veraltet
/// sein (z. B. inzwischen auf einem anderen Gerät gestartet).
const _actionToggle = 'toggle';
const _actionPause = 'pause';
const _categoryRunning = 'running';
const _categoryPaused = 'paused';

/// Erinnerung an den Start der Zeiterfassung (iOS; Android nativ, siehe
/// ReminderScheduler.kt). IDs 100–163 für die geplanten Erinnerungen.
const _reminderIdBase = 100;
const _reminderMaxCount = 64;
const _reminderChannelId = 'reminder';
const _actionStart = 'start';
const _categoryReminder = 'reminder';

/// Erinnerung beim Erreichen der Tagesstunden (iOS; Android nativ, siehe
/// TargetReminder.kt).
const _targetId = 200;

/// Erinnerung beim Erreichen der Wochenstunden (iOS; Android nativ, siehe
/// WeekTargetReminder.kt) – ebenfalls mit „Feierabend“ ([_categoryTarget]).
const _weekTargetId = 201;
const _actionFinish = 'finish';

/// Hinweis, dass das Stundenbudget des laufenden Projekts fast verbraucht
/// ist (iOS; Android nativ, siehe BudgetReminder.kt).
const _budgetId = 230;
const _categoryTarget = 'target';

/// Erinnerung an das Ende der Pause (iOS; Android nativ, siehe
/// BreakReminder.kt) – mit „Weiterarbeiten“ ([_actionStart]).
const _breakId = 210;
const _categoryBreak = 'breakOver';

/// Frage nach vergessenem Feierabend (iOS; Android nativ, siehe
/// ForgottenReminder.kt). Ein Tipp öffnet die App mit dem Vorschlag.
const _forgottenId = 240;

/// Frage oder Hinweis beim Betreten/Verlassen des Arbeitsorts (iOS; Android
/// nativ, siehe Presence.kt) – mit „Starten“ ([_categoryReminder]) bzw.
/// „Feierabend“ ([_categoryTarget]).
const _presenceId = 220;

/// Wird ausgeführt, wenn in der Benachrichtigung „Start“/„Pause“ gedrückt
/// wird, während die App im Hintergrund ist oder beendet wurde.
@pragma('vm:entry-point')
Future<void> notificationActionBackground(NotificationResponse response) async {
  final action = response.actionId;
  if (action != _actionToggle &&
      action != _actionStart &&
      action != _actionPause &&
      action != _actionFinish) {
    return;
  }
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final repo = Repository();
  final data = await repo.load();
  final now = DateTime.now();
  if (action == _actionFinish) {
    if (data.running != null) {
      Repository.toggle(data, now);
      await repo.saveSessions(data.sessions);
    }
    await repo.markStopped(now);
  } else if (action == _actionToggle ||
      (action == _actionStart && data.running == null) ||
      (action == _actionPause && data.running != null)) {
    final started = Repository.toggle(data, now,
        stoppedToday: await repo.stoppedOn(now));
    await repo.saveSessions(data.sessions);
    if (started) await repo.clearStopped();
  }
  await NotificationService.instance.init();
  await NotificationService.instance.update(data);
}

/// Steuerung der Arbeitszeit über den Benachrichtigungsbereich
/// (Android & iOS; im Browser nicht verfügbar).
///
/// Android: eigene, native Benachrichtigung (TrackingNotification.kt) mit
/// animiertem Statusleisten-Symbol, Live-Uhren und Symbol-Aktionen.
/// iOS: flutter_local_notifications mit Start/Pause-Aktion.
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  static const _native = MethodChannel('antatime/notification');
  bool _initialized = false;

  /// Wird aufgerufen, wenn die Aktion im Vordergrund ausgelöst wird (iOS).
  VoidCallback? onToggle;

  /// „Starten“ aus der Erinnerung im Vordergrund (iOS).
  VoidCallback? onStart;

  /// „Pause“ in der Benachrichtigung (iOS, im Vordergrund).
  VoidCallback? onPause;

  /// „Feierabend“ aus der Erinnerung an die Tagesstunden im Vordergrund (iOS).
  VoidCallback? onFinish;

  /// Wird aufgerufen, wenn die native Benachrichtigung die Daten geändert
  /// hat (Android).
  VoidCallback? onDataChanged;

  /// Die native Seite bittet um einen sofortigen Abgleich mit dem Server
  /// (regelmäßiger Hintergrund-Sync, Android).
  Future<void> Function()? onSyncNow;

  bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

  bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> init() async {
    if (!supported || _initialized) return;
    if (_isAndroid) {
      _native.setMethodCallHandler((call) async {
        if (call.method == 'dataChanged') onDataChanged?.call();
        if (call.method == 'syncNow') await onSyncNow?.call();
      });
    }
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    final darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: [
        DarwinNotificationCategory(_categoryRunning, actions: [
          DarwinNotificationAction.plain(_actionPause, 'Pause'),
        ]),
        DarwinNotificationCategory(_categoryPaused, actions: [
          DarwinNotificationAction.plain(_actionStart, 'Start'),
        ]),
        DarwinNotificationCategory(_categoryReminder, actions: [
          DarwinNotificationAction.plain(_actionStart, 'Starten'),
        ]),
        DarwinNotificationCategory(_categoryTarget, actions: [
          DarwinNotificationAction.plain(_actionFinish, 'Feierabend'),
        ]),
        DarwinNotificationCategory(_categoryBreak, actions: [
          DarwinNotificationAction.plain(_actionStart, 'Weiterarbeiten'),
        ]),
      ],
    );
    await _plugin.initialize(
      settings: InitializationSettings(android: android, iOS: darwin),
      onDidReceiveNotificationResponse: (r) {
        if (r.actionId == _actionToggle) onToggle?.call();
        if (r.actionId == _actionPause) onPause?.call();
        if (r.actionId == _actionStart) onStart?.call();
        if (r.actionId == _actionFinish) onFinish?.call();
      },
      onDidReceiveBackgroundNotificationResponse: notificationActionBackground,
    );
    _initialized = true;
  }

  Future<void> requestPermission() async {
    if (!supported || !_initialized) return;
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    await _plugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: false, sound: true);
  }

  /// Sync im Hintergrund ein-/ausschalten (Android): [active] = Sync
  /// eingerichtet und in den Einstellungen erlaubt.
  Future<void> setBackgroundSync(bool active) async {
    if (!supported || !_isAndroid) return;
    await _native.invokeMethod<void>('setBackgroundSync', active);
  }

  /// Meldet der nativen Seite, dass der Stand des Servers nach dem Start
  /// übernommen ist (oder das Warten darauf aufgegeben wurde).
  Future<void> reportSynced() async {
    if (!supported || !_isAndroid) return;
    await _native.invokeMethod<void>('synced');
  }

  Future<void> cancel() async {
    if (!supported || !_initialized) return;
    if (_isAndroid) {
      await _native.invokeMethod<void>('cancel');
    } else {
      await _plugin.cancel(id: _notificationId);
    }
  }

  /// Merkt sich die angezeigte Frage zum Arbeitsort gespeichert statt im
  /// Speicher: Gestellt hat sie womöglich eine Engine ohne Oberfläche.
  final _presenceStore = Repository();

  /// Arbeitsort betreten/verlassen (iOS): fragt nach ([PresenceOutcome.ask])
  /// oder weist auf den automatischen Start/Stopp hin
  /// ([PresenceOutcome.act]); sonst verschwindet eine überholte Frage.
  Future<void> showPresence(PresenceOutcome outcome,
      {required bool enter}) async {
    if (!supported || !_initialized || _isAndroid) return;
    if (outcome == PresenceOutcome.nothing) {
      await _presenceStore.savePresenceAsked(null);
      await _plugin.cancel(id: _presenceId);
      return;
    }
    final ask = outcome == PresenceOutcome.ask;
    final where = enter ? 'Arbeitsort erreicht' : 'Arbeitsort verlassen';
    await _presenceStore.savePresenceAsked(ask ? enter : null);
    await _plugin.show(
      id: _presenceId,
      title: ask
          ? where
          : (enter ? 'Zeiterfassung gestartet' : 'Zeiterfassung beendet'),
      body: ask
          ? (enter
              ? 'Zeiterfassung starten?'
              : 'Die Arbeitszeit läuft noch – Feierabend?')
          : where,
      notificationDetails: NotificationDetails(
        iOS: DarwinNotificationDetails(
          categoryIdentifier:
              ask ? (enter ? _categoryReminder : _categoryTarget) : null,
          presentSound: true,
          presentBadge: false,
        ),
      ),
    );
  }

  String? _projectsShown;

  /// Android: Zeichnet das Projekt-Widget neu, wenn sich geändert hat, was
  /// es zeigt (Projekte, Farben, Gruppen, Archiv, Reihenfolge). Den Stand
  /// liest die native Seite selbst (ProjectsWidget.kt).
  Future<void> updateProjectsWidget(AppData data) async {
    if (!supported || !_initialized || !_isAndroid) return;
    final s = data.settings.toJson();
    final shown = jsonEncode([
      [for (final p in data.projects) p.toJson()],
      for (final key in const [
        'projectBooking',
        'defaultProjectName',
        'projectOrder',
        'projectColors',
        'projectColorMap',
        'archivedProjects',
        'projectGrouping',
        'projectGroups',
      ])
        s[key],
    ]);
    // Auch beim ersten Mal zeichnen: Der Aufruf folgt auf eine Änderung
    // (z. B. vom Sync im Hintergrund), die das Widget noch nicht kennt.
    if (shown == _projectsShown) return;
    _projectsShown = shown;
    try {
      await _native.invokeMethod<void>('refreshProjects');
    } catch (_) {
      // Ohne native Seite (Tests): nichts zu zeichnen.
    }
  }

  /// Zeigt/aktualisiert die Steuer-Benachrichtigung passend zum Zustand.
  Future<void> update(AppData data) async {
    if (!supported || !_initialized) return;
    // Inzwischen gestartet bzw. beendet: Die Frage zum Arbeitsort ist überholt.
    if (!_isAndroid) {
      final asked = await _presenceStore.loadPresenceAsked();
      if (asked != null && asked == (data.running != null)) {
        await _presenceStore.savePresenceAsked(null);
        await _plugin.cancel(id: _presenceId);
      }
    }
    await _scheduleReminders(data);
    await _scheduleTargetReminder(data);
    await _scheduleWeekTargetReminder(data);
    await _scheduleBudgetReminder(data);
    await _scheduleBreakReminder(data);
    await _scheduleForgottenReminder(data);
    final now = DateTime.now();
    // iOS: Das Widget auf dem Startbildschirm bekommt den Stand von hier –
    // auch wenn die Benachrichtigung ausgeschaltet ist. (Android liest ihn
    // nativ, siehe TrackingWidget.kt.)
    await HomeWidget.instance.update(data);
    if (_isAndroid) {
      // Die native Seite liest den Zustand selbst aus den gespeicherten
      // Daten; die Zeiträume, in denen die Benachrichtigung auch ohne
      // laufende Arbeitszeit erscheint, bekommt sie von hier.
      await _native.invokeMethod<void>('setNotificationWindows', [
        for (final w in notificationWindows(data, now))
          '${w.$1.millisecondsSinceEpoch}-${w.$2.millisecondsSinceEpoch}',
      ]);
      // Freie Tage: Daran zeigen die Widgets statt Zeit und Start-Knopf ein
      // Bild und einen Gruß (FreeDays.kt).
      await _native.invokeMethod<void>(
          'setFreeDays', jsonEncode(freeDaysAhead(data, now, days: 60)));
      await _native.invokeMethod<void>('refresh');
      return;
    }
    // Wird nur aktualisiert, solange die App läuft (siehe AppState._tick).
    if (!data.settings.showNotification ||
        !trackingNotificationVisible(data, now)) {
      await cancel();
      return;
    }
    final calc = BalanceCalculator(data, now);
    final today = calc.statsFor(now);
    final running = data.running;
    final isRunning = running != null;

    final title = isRunning ? 'Arbeitszeit läuft' : 'Pausiert';
    final body = isRunning
        ? 'Seit ${formatTime(running.start)} · Soll heute ${formatDuration(today.target)}'
        : 'Heute gearbeitet: ${formatDuration(today.worked)} von ${formatDuration(today.target)}';

    final androidDetails = AndroidNotificationDetails(
      _channelId,
      'Zeiterfassung',
      channelDescription: 'Start/Pause der Arbeitszeit',
      importance: Importance.low,
      priority: Priority.low,
      ongoing: isRunning,
      autoCancel: false,
      onlyAlertOnce: true,
      playSound: false,
      enableVibration: false,
      showWhen: isRunning,
      // Chronometer zeigt die gesamte heutige Arbeitszeit live an.
      usesChronometer: isRunning,
      when: isRunning
          ? now.millisecondsSinceEpoch - today.worked.inMilliseconds
          : null,
      category: AndroidNotificationCategory.status,
      actions: [
        AndroidNotificationAction(
          _actionToggle,
          isRunning ? 'Pause' : 'Start',
          cancelNotification: false,
        ),
      ],
    );
    final darwinDetails = DarwinNotificationDetails(
      categoryIdentifier: isRunning ? _categoryRunning : _categoryPaused,
      presentSound: false,
      presentBadge: false,
    );

    await _plugin.show(
      id: _notificationId,
      title: title,
      body: body,
      notificationDetails:
          NotificationDetails(android: androidDetails, iOS: darwinDetails),
    );
  }

  /// Plant die Erinnerungen an den Start der Zeiterfassung neu (siehe
  /// [reminderTimes]). Erinnerungen für heute entfallen, sobald gestartet
  /// wurde.
  Future<void> _scheduleReminders(AppData data) async {
    final now = DateTime.now();
    final times = reminderTimes(data, now);
    if (_isAndroid) {
      // Nativ (AlarmManager): prüft beim Auslösen selbst, ob schon
      // gestartet wurde – auch nach Start über die Benachrichtigung.
      await _native.invokeMethod<void>('scheduleReminders',
          times.map((t) => t.millisecondsSinceEpoch).toList());
      return;
    }
    // Nach dem Start auch die bereits angezeigte Erinnerung von heute
    // entfernen (cancel entfernt geplante und angezeigte).
    final key = '${startedOn(data, now)}|'
        '${times.map((t) => t.millisecondsSinceEpoch).join(',')}';
    if (key == _scheduledReminders) return;
    _scheduledReminders = key;
    for (var i = 0; i < _reminderMaxCount; i++) {
      await _plugin.cancel(id: _reminderIdBase + i);
    }
    const details = NotificationDetails(
      android: AndroidNotificationDetails(_reminderChannelId, 'Erinnerung',
          channelDescription: 'Erinnerung an den Start der Zeiterfassung'),
      iOS: DarwinNotificationDetails(
        categoryIdentifier: _categoryReminder,
        presentSound: true,
        presentBadge: false,
      ),
    );
    for (var i = 0; i < times.length && i < _reminderMaxCount; i++) {
      await _plugin.zonedSchedule(
        id: _reminderIdBase + i,
        // Absoluter Zeitpunkt; die lokale Uhrzeit wurde bereits berechnet.
        scheduledDate: tz.TZDateTime.from(times[i], tz.UTC),
        title: 'Zeiterfassung starten?',
        body: 'Die Arbeitszeit wurde heute noch nicht gestartet.',
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  /// Zuletzt geplante Erinnerungen (iOS), um unnötiges Neuplanen zu sparen.
  String? _scheduledReminders;

  /// Plant die Benachrichtigung beim Erreichen der Tagesstunden (siehe
  /// [targetReachedAt]); bei Pause entfällt sie, beim Fortsetzen wird neu
  /// geplant.
  Future<void> _scheduleTargetReminder(AppData data) async {
    final now = DateTime.now();
    if (_isAndroid) {
      // Nativ (AlarmManager): plant nach jedem Start/Pause selbst neu –
      // auch über die Benachrichtigung bei geschlossener App.
      await _native.invokeMethod<void>('scheduleTargetReminder', [
        for (final e in targetReminderDays(data, now).entries)
          '${dayKey(e.key)}=${e.value.inMilliseconds}',
      ]);
      return;
    }
    // Zusammen mit den Wochenstunden erreicht: Dann kommt nur die gemeinsame
    // Benachrichtigung (siehe [_scheduleWeekTargetReminder]).
    final reached = targetReachedAt(data, now);
    final at = targetsCoincide(reached, weekTargetReachedAt(data, now))
        ? null
        : reached;
    final previous = _scheduledTarget;
    if (_targetPlanned && at == previous) return;
    _targetPlanned = true;
    _scheduledTarget = at;
    // Bereits angezeigte Benachrichtigung stehen lassen (cancel entfernt
    // auch angezeigte).
    final shown = previous != null && !previous.isAfter(now);
    if (!(at == null && shown)) await _plugin.cancel(id: _targetId);
    if (at == null) return;
    final target = BalanceCalculator(data, now).statsFor(now).target;
    await _plugin.zonedSchedule(
      id: _targetId,
      scheduledDate: tz.TZDateTime.from(at, tz.UTC),
      title: 'Tagesstunden erreicht',
      body: 'Heute ${formatDuration(target)} h gearbeitet – Feierabend?',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(_reminderChannelId, 'Erinnerung',
            channelDescription: 'Erinnerung an den Start der Zeiterfassung'),
        iOS: DarwinNotificationDetails(
          categoryIdentifier: _categoryTarget,
          presentSound: true,
          presentBadge: false,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  /// Zuletzt geplanter Zeitpunkt (iOS), um unnötiges Neuplanen zu sparen.
  DateTime? _scheduledTarget;
  bool _targetPlanned = false;

  /// Plant die Benachrichtigung beim Erreichen der Wochenstunden (siehe
  /// [weekTargetReachedAt]), wie [_scheduleTargetReminder].
  Future<void> _scheduleWeekTargetReminder(AppData data) async {
    final now = DateTime.now();
    if (_isAndroid) {
      await _native.invokeMethod<void>('scheduleWeekTargetReminder', [
        for (final e in weekTargetReminderWeeks(data, now).entries)
          '${dayKey(e.key)}=${e.value.inMilliseconds}',
      ]);
      return;
    }
    final at = weekTargetReachedAt(data, now);
    // Zur selben Zeit sind auch die Tagesstunden erreicht: eine gemeinsame
    // Benachrichtigung.
    final both = targetsCoincide(targetReachedAt(data, now), at);
    final previous = _scheduledWeekTarget;
    if (_weekTargetPlanned && at == previous && both == _weekTargetBoth) {
      return;
    }
    _weekTargetPlanned = true;
    _scheduledWeekTarget = at;
    _weekTargetBoth = both;
    // Bereits angezeigte Benachrichtigung stehen lassen (cancel entfernt
    // auch angezeigte).
    final shown = previous != null && !previous.isAfter(now);
    if (!(at == null && shown)) await _plugin.cancel(id: _weekTargetId);
    if (at == null) return;
    final calc = BalanceCalculator(data, now);
    final target = weekTarget(calc, weekStartOf(now));
    await _plugin.zonedSchedule(
      id: _weekTargetId,
      scheduledDate: tz.TZDateTime.from(at, tz.UTC),
      title: both ? 'Tages- und Wochenstunden erreicht' : 'Wochenstunden erreicht',
      body: both
          ? 'Heute ${formatDuration(calc.statsFor(now).target)} h und diese '
              'Woche ${formatDuration(target)} h gearbeitet – Feierabend?'
          : 'Diese Woche ${formatDuration(target)} h gearbeitet – '
              'Feierabend?',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(_reminderChannelId, 'Erinnerung',
            channelDescription: 'Erinnerung an den Start der Zeiterfassung'),
        iOS: DarwinNotificationDetails(
          categoryIdentifier: _categoryTarget,
          presentSound: true,
          presentBadge: false,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  /// Zuletzt geplanter Zeitpunkt (iOS), um unnötiges Neuplanen zu sparen.
  DateTime? _scheduledWeekTarget;
  bool _weekTargetPlanned = false;
  bool _weekTargetBoth = false;

  /// Plant die Erinnerung an das Ende der Pause (siehe [breakReminderAt]);
  /// beim Weiterarbeiten oder „Feierabend“ entfällt sie samt einer bereits
  /// angezeigten.
  Future<void> _scheduleBreakReminder(AppData data) async {
    if (_isAndroid) {
      // Nativ (AlarmManager): liest Einstellungen und Arbeitszeiten selbst
      // und plant nach jedem Start/Pause über die Benachrichtigung neu.
      await _native.invokeMethod<void>('scheduleBreakReminder');
      return;
    }
    final now = DateTime.now();
    final at = breakReminderAt(data, now,
        stoppedToday: await Repository().stoppedOn(now));
    if (_breakPlanned && at == _scheduledBreak) return;
    final before = _scheduledBreak;
    _breakPlanned = true;
    _scheduledBreak = at;
    // Schon fällig: angezeigt (oder verpasst) – stehen lassen, nicht erneut.
    // Eine zuvor für später geplante gilt aber nicht mehr.
    if (at != null && !at.isAfter(now)) {
      if (before != null && before.isAfter(now)) {
        await _plugin.cancel(id: _breakId);
      }
      return;
    }
    await _plugin.cancel(id: _breakId);
    if (at == null) return;
    final length = data.settings.breakReminderLength;
    final since = at.subtract(Duration(minutes: length));
    await _plugin.zonedSchedule(
      id: _breakId,
      scheduledDate: tz.TZDateTime.from(at, tz.UTC),
      title: 'Pause vorbei',
      body: '$length Minuten Pause seit ${formatTime(since)} Uhr – '
          'weiterarbeiten?',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(_reminderChannelId, 'Erinnerung',
            channelDescription: 'Erinnerung an den Start der Zeiterfassung'),
        iOS: DarwinNotificationDetails(
          categoryIdentifier: _categoryBreak,
          presentSound: true,
          presentBadge: false,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  /// Plant den Hinweis, dass das Budget des laufenden Projekts fast
  /// verbraucht ist (siehe [budgetWarningAt]).
  Future<void> _scheduleBudgetReminder(AppData data) async {
    // Ohne Budgets nichts zusammenzählen – aber eine geplante absagen.
    final any = data.projects.any((p) => data.budgetOf(p.id) != null);
    final now = DateTime.now();
    final calc = BalanceCalculator(data, now);
    final usage = any ? projectUsage(calc) : const <String?, Duration>{};
    if (_isAndroid) {
      // Nativ: plant nach Start, Pause und Projektwechsel selbst neu.
      await _native.invokeMethod<void>('scheduleBudgetReminder',
          jsonEncode(budgetReminders(calc, usage)));
      return;
    }
    final at = any ? budgetWarningAt(calc, usage) : null;
    final previous = _scheduledBudget;
    // Schon angezeigt: stehen lassen (cancel entfernt auch angezeigte).
    final shown = previous != null && !previous.isAfter(now);
    if (!(at == null && shown)) await _plugin.cancel(id: _budgetId);
    _scheduledBudget = at ?? (shown ? previous : null);
    if (at == null) return;
    await _plugin.zonedSchedule(
      id: _budgetId,
      scheduledDate: tz.TZDateTime.from(at, tz.UTC),
      title: 'Stundenbudget fast verbraucht',
      body: budgetWarningText(data, data.running?.projectId),
      notificationDetails: const NotificationDetails(
        iOS: DarwinNotificationDetails(presentSound: true, presentBadge: false),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  /// Zuletzt geplanter Zeitpunkt des Budget-Hinweises (iOS).
  DateTime? _scheduledBudget;

  /// Zuletzt geplanter Zeitpunkt (iOS), um unnötiges Neuplanen zu sparen.
  DateTime? _scheduledBreak;
  bool _breakPlanned = false;

  /// Plant die Frage nach vergessenem Feierabend (siehe [forgottenStop]);
  /// sobald die Zeit nicht mehr läuft, entfällt sie samt einer bereits
  /// angezeigten.
  Future<void> _scheduleForgottenReminder(AppData data) async {
    final now = DateTime.now();
    final snooze = await _presenceStore.loadForgottenSnooze();
    if (_isAndroid) {
      // Nativ (AlarmManager), wie die Tagesstunden.
      await _native.invokeMethod<void>('scheduleForgottenReminder', {
        'days': [
          for (final e in forgottenReminderDays(data, now).entries)
            '${dayKey(e.key)}=${e.value.inMilliseconds}',
        ],
        'snoozedUntil': snooze?.millisecondsSinceEpoch ?? 0,
      });
      return;
    }
    final stop =
        forgottenStop(BalanceCalculator(data, now), snoozedUntil: snooze);
    final at = stop?.askAt;
    if (_forgottenPlanned && at == _scheduledForgotten) return;
    final before = _scheduledForgotten;
    _forgottenPlanned = true;
    _scheduledForgotten = at;
    // Schon fällig: angezeigt (oder verpasst) – die App fragt selbst. Eine
    // zuvor für später geplante gilt aber nicht mehr.
    if (stop != null && stop.dueAt(now)) {
      if (before != null && before.isAfter(now)) {
        await _plugin.cancel(id: _forgottenId);
      }
      return;
    }
    await _plugin.cancel(id: _forgottenId);
    if (stop == null) return;
    await _plugin.zonedSchedule(
      id: _forgottenId,
      scheduledDate: tz.TZDateTime.from(stop.askAt, tz.UTC),
      title: forgottenTitle,
      body: forgottenBody(stop.since),
      notificationDetails: const NotificationDetails(
        iOS: DarwinNotificationDetails(presentSound: true, presentBadge: false),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  /// Zuletzt geplanter Zeitpunkt (iOS), um unnötiges Neuplanen zu sparen.
  DateTime? _scheduledForgotten;
  bool _forgottenPlanned = false;
}
