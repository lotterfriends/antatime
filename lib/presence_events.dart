import 'notification_service.dart';
import 'presence.dart';
import 'repository.dart';

/// Was nach dem Betreten/Verlassen des Arbeitsorts zu tun ist.
enum PresenceOutcome {
  /// Nichts – ausgeschaltet, oder die Zeit läuft schon bzw. gar nicht.
  nothing,

  /// Per Benachrichtigung fragen.
  ask,

  /// Die Zeiterfassung starten bzw. beenden (und darauf hinweisen).
  act,
}

/// Entscheidet für iOS, was beim Betreten ([enter]) bzw. Verlassen des
/// Arbeitsorts geschieht. (Android entscheidet nativ, siehe Presence.kt.)
PresenceOutcome presenceOutcome(
  PresenceConfig config, {
  required bool enter,
  required bool running,
}) {
  if (!config.hasPlace || enter == running) return PresenceOutcome.nothing;
  return switch (enter ? config.placeEnter : config.placeLeave) {
    PresenceAction.off => PresenceOutcome.nothing,
    PresenceAction.notify => PresenceOutcome.ask,
    PresenceAction.auto => PresenceOutcome.act,
  };
}

/// iOS hat die App im Hintergrund geweckt, weil der Arbeitsort betreten
/// oder verlassen wurde, und es läuft keine Oberfläche (siehe
/// `presenceBackground` in main.dart und WorkPlace in AppDelegate.swift).
/// Arbeitet wie die Aktionen der Benachrichtigung direkt auf den
/// gespeicherten Daten.
Future<void> presenceEventInBackground({required bool enter}) async {
  final repo = Repository();
  final data = await repo.load();
  final config = await repo.loadPresence();
  final outcome =
      presenceOutcome(config, enter: enter, running: data.running != null);
  final notifications = NotificationService.instance;
  await notifications.init();
  if (outcome == PresenceOutcome.act) {
    final now = DateTime.now();
    Repository.toggle(data, now, stoppedToday: await repo.stoppedOn(now));
    await repo.saveSessions(data.sessions);
    if (enter) {
      await repo.clearStopped();
    } else {
      await repo.markStopped(now);
    }
    await notifications.update(data);
  }
  await notifications.showPresence(outcome, enter: enter);
}
