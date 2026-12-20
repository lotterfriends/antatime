import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'balance.dart';
import 'free_day.dart';
import 'labour_law.dart';
import 'models.dart';
import 'notification_service.dart';
import 'repository.dart';

/// Stand für das Widget auf dem Startbildschirm (iOS, siehe
/// ios/AnTaTimeWidget). Das Widget rechnet daraus selbst weiter, solange
/// sich nichts ändert:
///
///  * `at`: Zeitpunkt des Stands (ms seit 1970)
///  * `worked`: bis dahin heute gearbeitet (ms, nach Pausenabzug)
///  * `running`: läuft die Arbeitszeit?
///  * `since`: Beginn der laufenden Arbeitszeit bzw. Ende der letzten von
///    heute (Beginn der Pause), sonst `null`
///  * `standstill`: so lange steht die Zeit noch still, weil gerade fehlende
///    Pause abgezogen wird (ms, 0 = sie wächst normal)
///  * `freeDays`: freie Tage ab heute ([freeDaysAhead]) – daran zeigt das
///    Widget statt Zeit und Knopf ein Bild und einen Gruß, solange nichts
///    erfasst ist
///
/// Android liest die Daten nativ (TrackingWidget.kt) und braucht das nicht;
/// die freien Tage bekommt es über `setFreeDays` (notification_service.dart).
Map<String, Object?> homeWidgetSnapshot(AppData data, DateTime now) {
  final calc = BalanceCalculator(data, now);
  final today = calc.statsFor(now);
  final running = data.running;
  var standstill = Duration.zero;
  if (running != null && calc.settingsFor(now).deductsLegalBreaks) {
    // Wie TrackingStore.todayStandstillMs: Ab welcher erfassten Zeit wächst
    // die Arbeitszeit nach Abzug wieder?
    const ms = Duration(milliseconds: 1);
    final until = grossForNet(today.worked + ms, today.legalBreaks) - ms;
    final rest = until - today.grossWorked;
    if (rest > Duration.zero) standstill = rest;
  }
  DateTime? lastEnd;
  for (final s in today.sessions) {
    final end = today.endOf(s);
    if (end != null && (lastEnd == null || end.isAfter(lastEnd))) lastEnd = end;
  }
  return {
    'at': now.millisecondsSinceEpoch,
    'worked': today.worked.inMilliseconds,
    'running': running != null,
    'since': (running?.start ?? lastEnd)?.millisecondsSinceEpoch,
    'standstill': standstill.inMilliseconds,
    // Lange genug für Urlaub oder Krankheit, ohne dass die App geöffnet
    // wird: Das Widget plant jede Mitternacht aus demselben Stand neu.
    'freeDays': freeDaysAhead(data, now, days: 60),
  };
}

/// Widget auf dem Startbildschirm (iOS): bekommt nach jeder Änderung den
/// Stand ([homeWidgetSnapshot]) und meldet Start/Pause aus dem Widget.
///
/// Android braucht dafür nichts von hier: TrackingWidget.kt liest den
/// Zustand nativ und schaltet über denselben Weg wie die Benachrichtigung.
class HomeWidget {
  HomeWidget._();
  static final instance = HomeWidget._();

  static const _native = MethodChannel('antatime/widget');

  bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Start/Pause aus dem Widget, während die Oberfläche läuft. Ohne
  /// Oberfläche schaltet `widgetBackground` (main.dart) um.
  void listen(Future<void> Function() toggle) {
    if (!supported) return;
    _native.setMethodCallHandler((call) async {
      if (call.method == 'toggle') await toggle();
    });
  }

  /// Gibt dem Widget den Stand von [data] und lässt es neu zeichnen.
  Future<void> update(AppData data) async {
    if (!supported) return;
    try {
      await _native.invokeMethod<void>(
          'update', jsonEncode(homeWidgetSnapshot(data, DateTime.now())));
    } on MissingPluginException {
      // In dieser Engine nicht eingerichtet – das Widget bleibt beim alten
      // Stand, bis die App das nächste Mal etwas ändert.
    }
  }

  /// Meldet der nativen Seite, dass das Umschalten ohne Oberfläche fertig ist.
  Future<void> _done() async {
    try {
      await _native.invokeMethod<void>('done');
    } on MissingPluginException {
      // Nichts wartet darauf.
    }
  }
}

/// iOS: Start/Pause im Widget, während keine Oberfläche läuft – gestartet
/// von HomeWidgetChannel (ios/Runner/HomeWidgetChannel.swift) in einer
/// eigenen Engine. Arbeitet wie die Aktionen der Benachrichtigung direkt
/// auf den gespeicherten Daten.
Future<void> homeWidgetToggleInBackground() async {
  try {
    final repo = Repository();
    final data = await repo.load();
    final now = DateTime.now();
    final started = Repository.toggle(data, now,
        stoppedToday: await repo.stoppedOn(now));
    await repo.saveSessions(data.sessions);
    if (started) await repo.clearStopped();
    final notifications = NotificationService.instance;
    await notifications.init();
    // Zieht Erinnerungen und Benachrichtigung nach und gibt dem Widget den
    // neuen Stand.
    await notifications.update(data);
  } finally {
    await HomeWidget.instance._done();
  }
}
