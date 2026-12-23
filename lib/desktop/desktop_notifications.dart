import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:window_manager/window_manager.dart';

import '../app_state.dart';
import '../forgotten_stop.dart';
import '../format.dart';
import '../project_budget.dart';
import '../reminder.dart';

/// Desktop-Benachrichtigungen:
///
///  * Nach dem Autostart fragen, ob die Zeiterfassung beginnen soll – mit
///    „Jetzt starten“-Knopf. Wird die Arbeitszeit anderweitig gestartet
///    (Fenster, Infobereich, Sync), wird die Frage entfernt.
///  * Sobald heute die Tagesstunden bzw. in dieser Woche die Wochenstunden
///    erreicht sind, darauf hinweisen – mit „Feierabend“-Knopf.
///  * Sobald das Stundenbudget des laufenden Projekts fast verbraucht ist,
///    darauf hinweisen (siehe [budgetWarningAt]).
///  * Am Ende einer Pause erinnern (siehe [breakReminderAt]) – mit
///    „Weiterarbeiten“-Knopf.
///  * Läuft die Zeit ungewöhnlich lange, nach vergessenem Feierabend fragen
///    (siehe [forgottenStop]); die Endzeit schlägt das Fenster vor.
///
/// Ein Klick auf die Benachrichtigung selbst öffnet das Fenster.
class DesktopNotifications {
  DesktopNotifications._();
  static final instance = DesktopNotifications._();

  static const _id = 2;
  static const _targetId = 3;
  static const _breakId = 4;
  static const _weekTargetId = 5;
  static const _forgottenId = 6;
  static const _budgetId = 8;
  static const _actionStart = 'start';
  static const _actionFinish = 'finish';
  static const _payloadOpen = 'open';
  static const _category = 'startPrompt';
  static const _categoryTarget = 'target';
  static const _categoryBreak = 'breakOver';

  final _plugin = FlutterLocalNotificationsPlugin();
  AppState? _state;
  bool _initialized = false;
  bool _shown = false;

  static bool get supported =>
      !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS);

  Future<void> _init() async {
    if (_initialized) return;
    await _plugin.initialize(
      settings: InitializationSettings(
        linux: LinuxInitializationSettings(
          defaultActionName: 'AnTaTime öffnen',
          defaultIcon: _linuxIcon(),
        ),
        macOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          notificationCategories: [
            DarwinNotificationCategory(_category, actions: [
              DarwinNotificationAction.plain(_actionStart, 'Jetzt starten'),
            ]),
            DarwinNotificationCategory(_categoryTarget, actions: [
              DarwinNotificationAction.plain(_actionFinish, 'Feierabend'),
            ]),
            DarwinNotificationCategory(_categoryBreak, actions: [
              DarwinNotificationAction.plain(_actionStart, 'Weiterarbeiten'),
            ]),
          ],
        ),
        windows: const WindowsInitializationSettings(
          appName: 'AnTaTime',
          appUserModelId: 'lotterfriends.AnTaTime',
          guid: '5f3c2a8e-9d41-4b6e-a7c3-1e2f8b9d0c64',
        ),
      ),
      onDidReceiveNotificationResponse: _onResponse,
    );
    _initialized = true;
  }

  /// Fenster-Symbol (Tarball/AppImage: neben der Programmdatei, .deb: Theme).
  static LinuxNotificationIcon? _linuxIcon() {
    if (!Platform.isLinux) return null;
    final bundled = File(
        '${File(Platform.resolvedExecutable).parent.path}/data/antatime.png');
    return bundled.existsSync()
        ? FilePathLinuxIcon(bundled.path)
        : ThemeLinuxIcon('com.lotterfriends.antatime');
  }

  /// macOS fragt einmalig nach der Erlaubnis für Benachrichtigungen; am
  /// besten beim Einschalten des Autostarts aufrufen.
  Future<void> requestPermission() async {
    if (!supported) return;
    try {
      await _init();
      await _plugin
          .resolvePlatformSpecificImplementation<
              MacOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: false, sound: true);
    } on Exception catch (e) {
      debugPrint('Startfrage: $e');
    }
  }

  /// Zeigt die Frage, sofern die Arbeitszeit nicht schon läuft.
  Future<void> show(AppState state) async {
    if (!supported || state.isRunning) return;
    _state = state;
    try {
      await _init();
      await requestPermission();
      await _plugin.show(
        id: _id,
        title: 'Zeiterfassung starten?',
        body: 'AnTaTime wurde mit dem System gestartet. '
            'Soll die Arbeitszeit jetzt laufen?',
        payload: _payloadOpen,
        notificationDetails: const NotificationDetails(
          linux: LinuxNotificationDetails(
            actions: [
              LinuxNotificationAction(key: _actionStart, label: 'Jetzt starten'),
            ],
            // Bleibt stehen, bis darauf reagiert wird.
            resident: true,
            timeout: LinuxNotificationTimeout.expiresNever(),
            category: LinuxNotificationCategory.presence,
          ),
          macOS: DarwinNotificationDetails(categoryIdentifier: _category),
          windows: WindowsNotificationDetails(
            actions: [
              WindowsAction(content: 'Jetzt starten', arguments: _actionStart),
            ],
            duration: WindowsNotificationDuration.long,
          ),
        ),
      );
      _shown = true;
      state.addListener(_onStateChanged);
    } on Exception catch (e) {
      debugPrint('Startfrage: $e');
    }
  }

  /// Beobachtet die Arbeitszeit, um beim Erreichen der Tages- und der
  /// Wochenstunden zu benachrichtigen (siehe [targetReachedAt],
  /// [weekTargetReachedAt]).
  Future<void> watchTarget(AppState state) async {
    if (!supported) return;
    _state = state;
    state.addListener(_checkTargets);
    _checkTargets();
    state.addListener(_checkBudget);
    _checkBudget();
    state.addListener(_checkBreak);
    _checkBreak();
    state.addListener(_checkForgotten);
    _checkForgotten();
    final s = state.data.settings;
    if (s.targetReminder ||
        s.weekTargetReminder ||
        s.breakReminder ||
        s.forgottenReminder ||
        (s.projectBooking &&
            s.projectBudgeting &&
            s.projectBudgets.isNotEmpty)) {
      await requestPermission();
    }
  }

  /// Laufendes Projekt, dessen Budget noch nicht fast verbraucht ist, und
  /// wann es so weit ist.
  ({String project, DateTime at})? _budgetExpected;

  void _checkBudget() {
    final state = _state;
    if (state == null) return;
    final data = state.data;
    final id = data.projectById(data.running?.projectId)?.id;
    final expected = _budgetExpected;
    if (id == null || data.budgetOf(id) == null) {
      _budgetExpected = null;
      return;
    }
    final at = budgetWarningAt(state.calc, state.usageByProject);
    _budgetExpected = at == null ? null : (project: id, at: at);
    // Wie bei den Tagesstunden nur, wenn es während des Laufens so weit
    // war – nicht beim Programmstart oder nach einer Änderung des Budgets.
    if (at != null ||
        expected == null ||
        expected.project != id ||
        state.now.isBefore(expected.at)) {
      return;
    }
    unawaited(_showBudget(budgetWarningText(data, id)));
  }

  Future<void> _showBudget(String body) async {
    try {
      await _init();
      await requestPermission();
      await _plugin.show(
        id: _budgetId,
        title: 'Stundenbudget fast verbraucht',
        body: body,
        payload: _payloadOpen,
        notificationDetails: const NotificationDetails(
          linux: LinuxNotificationDetails(
              category: LinuxNotificationCategory.presence),
          macOS: DarwinNotificationDetails(),
          windows: WindowsNotificationDetails(),
        ),
      );
    } on Exception catch (e) {
      debugPrint('Stundenbudget: $e');
    }
  }

  /// Zeitpunkt der Erinnerung an das Ende der Pause, auf den [_breakTimer]
  /// wartet bzw. zu dem sie angezeigt wurde.
  DateTime? _breakAt;
  Timer? _breakTimer;
  bool _breakShown = false;

  void _checkBreak() {
    final state = _state;
    if (state == null) return;
    final now = DateTime.now();
    final at = breakReminderAt(state.data, now,
        stoppedToday: state.stoppedToday);
    if (at == _breakAt) return;
    _breakAt = at;
    _breakTimer?.cancel();
    _breakTimer = null;
    // Weitergearbeitet, Feierabend oder ausgeschaltet: Erinnerung entfernen.
    if (_breakShown) {
      _breakShown = false;
      unawaited(_cancel(_breakId));
    }
    // Schon vorbei (z. B. beim Programmstart): nicht nachträglich erinnern.
    if (at == null || !at.isAfter(now)) return;
    _breakTimer = Timer(at.difference(now), () => _showBreak(state, at));
  }

  Future<void> _showBreak(AppState state, DateTime at) async {
    _breakTimer = null;
    // Z. B. nach dem Ruhezustand: nur, wenn noch immer Pause ist.
    if (breakReminderAt(state.data, DateTime.now(),
            stoppedToday: state.stoppedToday) !=
        at) {
      return;
    }
    final length = state.data.settings.breakReminderLength;
    final since = at.subtract(Duration(minutes: length));
    try {
      await _init();
      await _plugin.show(
        id: _breakId,
        title: 'Pause vorbei',
        body: '$length Minuten Pause seit ${formatTime(since)} Uhr – '
            'weiterarbeiten?',
        payload: _payloadOpen,
        notificationDetails: const NotificationDetails(
          linux: LinuxNotificationDetails(
            actions: [
              LinuxNotificationAction(
                  key: _actionStart, label: 'Weiterarbeiten'),
            ],
            // Bleibt stehen, bis weitergearbeitet wird.
            resident: true,
            timeout: LinuxNotificationTimeout.expiresNever(),
            category: LinuxNotificationCategory.presence,
          ),
          macOS: DarwinNotificationDetails(categoryIdentifier: _categoryBreak),
          windows: WindowsNotificationDetails(
            actions: [
              WindowsAction(content: 'Weiterarbeiten', arguments: _actionStart),
            ],
            duration: WindowsNotificationDuration.long,
          ),
        ),
      );
      _breakShown = true;
    } on Exception catch (e) {
      debugPrint('Ende der Pause: $e');
    }
  }

  /// Zeitpunkt, zu dem zuletzt nach vergessenem Feierabend gefragt wurde.
  DateTime? _forgottenAt;

  /// Fragt anders als die übrigen Erinnerungen auch nachträglich: Der
  /// Rechner war womöglich über Nacht aus oder im Ruhezustand.
  void _checkForgotten() {
    final state = _state;
    if (state == null) return;
    final stop = state.forgotten;
    final at = stop != null && stop.dueAt(state.now) ? stop.askAt : null;
    if (at == _forgottenAt) return;
    _forgottenAt = at;
    unawaited(
        at == null ? _cancel(_forgottenId) : _showForgotten(stop!.since));
  }

  Future<void> _showForgotten(DateTime since) async {
    try {
      await _init();
      await _plugin.show(
        id: _forgottenId,
        title: forgottenTitle,
        body: forgottenBody(since),
        payload: _payloadOpen,
        notificationDetails: const NotificationDetails(
          linux: LinuxNotificationDetails(
            // Bleibt stehen, bis darauf reagiert wird.
            resident: true,
            timeout: LinuxNotificationTimeout.expiresNever(),
            category: LinuxNotificationCategory.presence,
          ),
          macOS: DarwinNotificationDetails(),
          windows: WindowsNotificationDetails(
            duration: WindowsNotificationDuration.long,
          ),
        ),
      );
    } on Exception catch (e) {
      debugPrint('Vergessener Feierabend: $e');
    }
  }

  Future<void> _cancel(int id) async {
    try {
      await _plugin.cancel(id: id);
    } on Exception catch (e) {
      debugPrint('Benachrichtigung entfernen: $e');
    }
  }

  /// Erwartete Zeitpunkte, zu denen das Soll des Tages bzw. der Woche
  /// erreicht wird, solange die Arbeitszeit läuft und es noch nicht erreicht
  /// ist.
  DateTime? _targetAt;
  DateTime? _weekTargetAt;

  /// Beide werden zur selben Zeit erreicht (siehe [targetsCoincide]): Dann
  /// gibt es eine gemeinsame Benachrichtigung.
  bool _targetsTogether = false;

  void _checkTargets() {
    final state = _state;
    if (state == null) return;
    final now = state.now;
    final s = state.data.settings;
    final dayAt = targetReachedAt(state.data, now);
    final weekAt = weekTargetReachedAt(state.data, now);
    final dayExpected = _targetAt;
    final weekExpected = _weekTargetAt;
    _targetAt = dayAt;
    _weekTargetAt = weekAt;
    // Nur benachrichtigen, wenn das Soll während des Laufens erreicht wurde
    // (nicht nach Pause, Ausschalten oder beim Programmstart).
    bool due(DateTime? at, DateTime? expected, bool enabled) =>
        at == null &&
        expected != null &&
        !now.isBefore(expected) &&
        state.isRunning &&
        enabled;
    final dayDue = due(dayAt, dayExpected, s.targetReminder);
    final weekDue = due(weekAt, weekExpected, s.weekTargetReminder);
    // Solange die Wochenstunden noch ausstehen, gilt der aktuelle Stand –
    // außer die Tagesstunden sind gerade eben (kurz vorher) erreicht.
    if (weekAt != null && !dayDue) {
      _targetsTogether = targetsCoincide(dayAt, weekAt);
    }
    final together = _targetsTogether;
    if (weekDue) _targetsTogether = false;
    final dayTarget = formatDuration(state.calc.statsFor(now).target);
    if (dayDue && !together) {
      _showTarget(
        id: _targetId,
        title: 'Tagesstunden erreicht',
        body: 'Heute $dayTarget h gearbeitet – Feierabend?',
      );
    }
    if (weekDue) {
      final weekly =
          formatDuration(weekTarget(state.calc, weekStartOf(now)));
      _showTarget(
        id: _weekTargetId,
        title: together
            ? 'Tages- und Wochenstunden erreicht'
            : 'Wochenstunden erreicht',
        body: together
            ? 'Heute $dayTarget h und diese Woche $weekly h gearbeitet – '
                'Feierabend?'
            : 'Diese Woche $weekly h gearbeitet – Feierabend?',
      );
    }
  }

  Future<void> _showTarget({
    required int id,
    required String title,
    required String body,
  }) async {
    try {
      await _init();
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        payload: _payloadOpen,
        notificationDetails: const NotificationDetails(
          linux: LinuxNotificationDetails(
            actions: [
              LinuxNotificationAction(key: _actionFinish, label: 'Feierabend'),
            ],
            category: LinuxNotificationCategory.presence,
          ),
          macOS: DarwinNotificationDetails(categoryIdentifier: _categoryTarget),
          windows: WindowsNotificationDetails(
            actions: [
              WindowsAction(content: 'Feierabend', arguments: _actionFinish),
            ],
          ),
        ),
      );
    } on Exception catch (e) {
      debugPrint('$title: $e');
    }
  }

  void _onStateChanged() {
    if (_state?.isRunning == true) _dismiss();
  }

  Future<void> _dismiss() async {
    if (!_shown) return;
    _shown = false;
    _state?.removeListener(_onStateChanged);
    try {
      await _plugin.cancel(id: _id);
    } on Exception catch (e) {
      debugPrint('Startfrage: $e');
    }
  }

  Future<void> _onResponse(NotificationResponse r) async {
    final state = _state;
    if (state == null) return;
    // Windows meldet die Argumente des Knopfs als actionId, beim Klick auf
    // die Benachrichtigung die payload.
    if (r.actionId == _actionStart) {
      await state.toggle(to: true);
      await _dismiss();
    } else if (r.actionId == _actionFinish) {
      await state.finishDay();
    } else {
      await _dismiss();
      await windowManager.show();
      await windowManager.focus();
    }
  }
}
