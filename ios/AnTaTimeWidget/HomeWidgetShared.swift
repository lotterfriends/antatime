import Foundation

/// Gemeinsam für die App (Runner) und das Widget (AnTaTimeWidget): Die App
/// schreibt den Stand (lib/home_widget.dart) in die App Group, das Widget
/// liest ihn von dort.
enum HomeWidgetShared {
  /// Muss in Runner.entitlements und AnTaTimeWidget.entitlements stehen.
  static let appGroup = "group.com.lotterfriends.antatime"

  /// Stand als JSON (siehe `homeWidgetSnapshot` in lib/home_widget.dart).
  static let snapshotKey = "snapshot"

  /// Art des Widgets für `WidgetCenter.reloadTimelines(ofKind:)`.
  static let kind = "AnTaTimeTracking"

  /// Art des Widgets nur mit der Arbeitszeit (ohne Knopf).
  static let timeKind = "AnTaTimeTime"
}
