import Flutter
import UIKit
import WidgetKit

/// Widget auf dem Startbildschirm (ios/AnTaTimeWidget, lib/home_widget.dart).
///
/// Die Dart-Seite schickt nach jeder Änderung den Stand (`update`); er
/// landet in der App Group, und das Widget wird neu gezeichnet. Start/Pause
/// im Widget ([ToggleTrackingIntent]) kommt hier an: Läuft die Oberfläche,
/// schaltet sie um, sonst `widgetBackground` (lib/main.dart) in einer
/// eigenen Engine ohne Oberfläche – wie beim Arbeitsort (WorkPlace in
/// AppDelegate.swift).
///
/// Als Plugin eingerichtet, damit auch die Engines ohne Oberfläche (für die
/// Aktionen der Benachrichtigung und den Arbeitsort) den Stand weitergeben.
final class HomeWidgetChannel: NSObject, FlutterPlugin {
  private static let name = "antatime/widget"

  /// Der Kanal der Engine mit Oberfläche.
  private static var main: FlutterMethodChannel?

  /// Engine ohne Oberfläche für Start/Pause und was danach zu tun ist.
  private static var headless: FlutterEngine?
  private static var headlessDone: (() -> Void)?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: name, binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(HomeWidgetChannel(), channel: channel)
  }

  /// Für die Engine mit Oberfläche: Start/Pause geht dann an sie.
  static func registerMain(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: name, binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(HomeWidgetChannel(), channel: channel)
    main = channel
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "update":
      if let json = call.arguments as? String {
        UserDefaults(suiteName: HomeWidgetShared.appGroup)?
          .set(json, forKey: HomeWidgetShared.snapshotKey)
        WidgetCenter.shared.reloadTimelines(ofKind: HomeWidgetShared.kind)
        WidgetCenter.shared.reloadTimelines(ofKind: HomeWidgetShared.timeKind)
      }
      result(nil)
    case "done":
      result(nil)
      // Nicht mitten in ihrem eigenen Aufruf abbauen.
      DispatchQueue.main.async { HomeWidgetChannel.finishHeadless() }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Start/Pause aus dem Widget (Main-Thread). [completion] läuft, sobald
  /// umgeschaltet ist – spätestens nach 20 Sekunden.
  static func toggle(completion: @escaping () -> Void) {
    let app = UIApplication.shared
    var task = UIBackgroundTaskIdentifier.invalid
    var finished = false
    let done = {
      guard !finished else { return }
      finished = true
      if task != .invalid {
        app.endBackgroundTask(task)
        task = .invalid
      }
      completion()
    }
    task = app.beginBackgroundTask(withName: "widget", expirationHandler: done)
    DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: done)
    guard let channel = main else {
      runHeadless(done: done)
      return
    }
    channel.invokeMethod("toggle", arguments: nil) { reply in
      // Die App startet gerade erst und hört noch nicht zu.
      if (reply as? NSObject) === FlutterMethodNotImplemented {
        HomeWidgetChannel.runHeadless(done: done)
      } else {
        done()
      }
    }
  }

  /// Ohne laufende Oberfläche: `widgetBackground` (lib/main.dart) in einer
  /// eigenen Engine ausführen; sie meldet sich mit `done`.
  private static func runHeadless(done: @escaping () -> Void) {
    finishHeadless()
    let engine = FlutterEngine(name: "widget", project: nil, allowHeadlessExecution: true)
    engine.run(
      withEntrypoint: "widgetBackground", libraryURI: nil, initialRoute: nil,
      entrypointArgs: [])
    GeneratedPluginRegistrant.register(with: engine)
    if let registrar = engine.registrar(forPlugin: "HomeWidgetChannel") {
      register(with: registrar)
    }
    headless = engine
    headlessDone = done
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
      if HomeWidgetChannel.headless === engine { HomeWidgetChannel.finishHeadless() }
    }
  }

  private static func finishHeadless() {
    let engine = headless
    let done = headlessDone
    headless = nil
    headlessDone = nil
    engine?.destroyContext()
    done?()
  }
}
