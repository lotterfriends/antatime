import AppIntents
import Foundation

/// Start/Pause aus dem Widget (ab iOS 17).
///
/// Gehört zu beiden Targets: Als `LiveActivityIntent` führt iOS es im
/// Prozess der App aus (und startet sie dafür bei Bedarf im Hintergrund) –
/// dort schaltet die Dart-Seite um wie bei einer Aktion der Benachrichtigung
/// (siehe HomeWidgetChannel.swift). Im Widget selbst gibt es nichts zu tun.
@available(iOS 17.0, *)
struct ToggleTrackingIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Start/Pause"
  static var description = IntentDescription("Startet oder pausiert die Zeiterfassung.")
  static var isDiscoverable: Bool = false

  init() {}

  func perform() async throws -> some IntentResult {
    #if !WIDGET_EXTENSION
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      DispatchQueue.main.async {
        HomeWidgetChannel.toggle { continuation.resume() }
      }
    }
    #endif
    return .result()
  }
}
