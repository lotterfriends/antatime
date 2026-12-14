import CoreLocation
import Flutter
import UIKit
// Für FlutterLocalNotificationsPlugin.setPluginRegistrantCallback (Benachrichtigungs-Aktionen im Hintergrund)
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Früh anlegen: iOS startet die App auch im Hintergrund, um das Betreten
    // oder Verlassen des Arbeitsorts zu melden.
    _ = WorkPlace.shared
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // Plugins auch im Hintergrund-Isolate für Benachrichtigungs-Aktionen registrieren.
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { (registry) in
      GeneratedPluginRegistrant.register(with: registry)
      // Auch von dort bekommt das Widget den neuen Stand.
      if let registrar = registry.registrar(forPlugin: "HomeWidgetChannel") {
        HomeWidgetChannel.register(with: registrar)
      }
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Widget auf dem Startbildschirm (HomeWidgetChannel.swift)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HomeWidgetChannel") {
      HomeWidgetChannel.registerMain(with: registrar)
    }
    let messenger = engineBridge.applicationRegistrar.messenger()
    WorkPlace.shared.register(messenger: messenger)
    registerUpdateChannel(messenger)
  }

  /// Updates (lib/update/): iOS-Apps können sich nicht selbst ersetzen – der
  /// Browser öffnet das Paket der neuen Version.
  private func registerUpdateChannel(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "antatime/update", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "open":
        if let text = call.arguments as? String, let url = URL(string: text),
           url.scheme == "https" || url.scheme == "http" {
          UIApplication.shared.open(url, options: [:]) { ok in result(ok) }
        } else {
          result(false)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Arbeitsort (lib/presence.dart): iOS überwacht die Zone selbst und meldet
/// das Betreten und Verlassen – auch bei beendeter App, die dafür im
/// Hintergrund gestartet wird. Positionen werden hier weder laufend
/// abgefragt noch gespeichert.
///
/// Was bei einem Ereignis geschieht, entscheidet die Dart-Seite
/// (lib/presence_events.dart): Läuft die App, über ihren Kanal; sonst in
/// einer eigenen Engine ohne Oberfläche (`presenceBackground` in main.dart).
///
/// Ein Arbeits-WLAN gibt es unter iOS nicht: Das System meldet Apps weder
/// das Verbinden noch das Trennen.
final class WorkPlace: NSObject, CLLocationManagerDelegate {
  static let shared = WorkPlace()

  private static let regionId = "work"

  private let manager = CLLocationManager()
  private var channel: FlutterMethodChannel?

  /// Antwort auf die gerade gestellte Berechtigungsfrage.
  private var pendingPermission: (() -> Void)?
  private var pendingLocation: FlutterResult?
  private let geocoder = CLGeocoder()
  private var headless: FlutterEngine?

  private override init() {
    super.init()
    manager.delegate = self
    NotificationCenter.default.addObserver(
      self, selector: #selector(didBecomeActive),
      name: UIApplication.didBecomeActiveNotification, object: nil)
  }

  func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "antatime/presence", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
    self.channel = channel
  }

  // MARK: Berechtigungen

  private var authorized: Bool {
    let status = manager.authorizationStatus
    return status == .authorizedWhenInUse || status == .authorizedAlways
  }

  /// Genauer Standort, solange die App benutzt wird.
  private var foreground: Bool {
    return authorized && manager.accuracyAuthorization == .fullAccuracy
  }

  /// Standort „Immer“ – nötig, damit iOS die Zone überwacht.
  private var background: Bool {
    return manager.authorizationStatus == .authorizedAlways
      && manager.accuracyAuthorization == .fullAccuracy
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "status":
      result([
        "fine": foreground,
        "background": background,
        "locationEnabled": CLLocationManager.locationServicesEnabled(),
        "playServices": true,
        "notifications": true,
        "backgroundInSettings": false,
      ])
    case "requestForeground":
      if foreground {
        result(true)
      } else if manager.authorizationStatus != .notDetermined {
        // Schon abgelehnt (oder nur ungefähr): iOS fragt nicht noch einmal.
        result(false)
      } else {
        ask({ [weak self] in result(self?.foreground ?? false) }) {
          manager.requestWhenInUseAuthorization()
        }
      }
    case "requestBackground":
      if background {
        result(true)
      } else if !foreground {
        result(false)
      } else {
        ask({ [weak self] in result(self?.background ?? false) }) {
          manager.requestAlwaysAuthorization()
        }
      }
    case "openAppSettings", "openLocationSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
      }
      result(nil)
    case "currentLocation":
      currentLocation(result)
    case "currentWifi":
      result(nil)
    case "geocode":
      geocode(call.arguments as? String, result)
    case "apply":
      result(apply(call.arguments as? String))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Stellt eine Berechtigungsfrage und antwortet mit [done], sobald der
  /// Dialog des Systems geschlossen ist.
  private func ask(_ done: @escaping () -> Void, request: () -> Void) {
    finishPermission()
    pendingPermission = done
    request()
    // Zeigt iOS keinen Dialog (die Frage wurde schon einmal beantwortet),
    // bleibt die App aktiv – dann gilt der jetzige Stand.
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
      if UIApplication.shared.applicationState == .active {
        self?.finishPermission()
      }
    }
  }

  private func finishPermission() {
    let done = pendingPermission
    pendingPermission = nil
    done?()
  }

  /// Der Dialog des Systems wurde geschlossen.
  @objc private func didBecomeActive() {
    guard pendingPermission != nil else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
      self?.finishPermission()
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    // Entzogen: iOS überwacht dann nicht mehr; die Einstellungen der App
    // weisen beim nächsten Öffnen darauf hin.
    if manager.authorizationStatus != .notDetermined
      && UIApplication.shared.applicationState == .active {
      finishPermission()
    }
  }

  // MARK: Aktueller Standort

  /// Einmalig den Standort bestimmen, um ihn als Arbeitsort zu übernehmen.
  private func currentLocation(_ result: @escaping FlutterResult) {
    guard foreground else {
      result(FlutterError(code: "permission", message: "Die Standortberechtigung fehlt", details: nil))
      return
    }
    failLocation("Der Standort ließ sich nicht bestimmen")
    pendingLocation = result
    manager.desiredAccuracy = kCLLocationAccuracyBest
    manager.requestLocation()
  }

  private func failLocation(_ message: String) {
    let result = pendingLocation
    pendingLocation = nil
    result?(FlutterError(code: "unavailable", message: message, details: nil))
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let result = pendingLocation, let location = locations.last else { return }
    pendingLocation = nil
    result([
      "latitude": location.coordinate.latitude,
      "longitude": location.coordinate.longitude,
      "accuracy": location.horizontalAccuracy,
    ])
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    failLocation("Der Standort ließ sich nicht bestimmen – ist er eingeschaltet?")
  }

  // MARK: Adresse

  /// Sucht die Koordinaten zu einer Adresse, um sie als Arbeitsort zu
  /// übernehmen. Dafür fragt iOS den Kartendienst von Apple – die
  /// eingegebene Adresse wird also dorthin gesendet. Eine Berechtigung ist
  /// dafür nicht nötig.
  private func geocode(_ query: String?, _ result: @escaping FlutterResult) {
    let text = (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty {
      result([[String: Any]]())
      return
    }
    geocoder.cancelGeocode()
    geocoder.geocodeAddressString(text) { placemarks, error in
      if let error = error {
        if (error as? CLError)?.code == .geocodeFoundNoResult {
          result([[String: Any]]())
        } else {
          result(FlutterError(
            code: "unavailable",
            message: "Die Adresse ließ sich nicht nachschlagen – besteht eine Internetverbindung?",
            details: nil))
        }
        return
      }
      var places = [[String: Any]]()
      for placemark in placemarks ?? [] {
        guard let coordinate = placemark.location?.coordinate else { continue }
        let town = [placemark.postalCode, placemark.locality]
          .compactMap { $0 }.joined(separator: " ")
        let parts: [String?] = [placemark.name, town, placemark.country]
        let label = parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        places.append([
          "latitude": coordinate.latitude,
          "longitude": coordinate.longitude,
          "label": label.isEmpty ? text : label,
        ])
      }
      result(places)
    }
  }

  // MARK: Zone

  /// Richtet die Zone nach den Einstellungen ein (JSON wie
  /// `PresenceConfig.toJson` in Dart) oder baut sie ab. Liefert eine
  /// Fehlermeldung oder `nil`.
  private func apply(_ json: String?) -> String? {
    for region in manager.monitoredRegions where region.identifier == WorkPlace.regionId {
      manager.stopMonitoring(for: region)
    }
    guard let json = json, let data = json.data(using: .utf8),
          let parsed = try? JSONSerialization.jsonObject(with: data),
          let config = parsed as? [String: Any],
          let latitude = (config["latitude"] as? NSNumber)?.doubleValue,
          let longitude = (config["longitude"] as? NSNumber)?.doubleValue
    else { return nil }
    let enter = (config["placeEnter"] as? String ?? "off") != "off"
    let leave = (config["placeLeave"] as? String ?? "off") != "off"
    guard enter || leave else { return nil }
    guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else {
      return "Dieses Gerät kann keine Zone um den Arbeitsort überwachen"
    }
    guard background else { return "Die Standortberechtigung fehlt" }
    let radius = (config["radius"] as? NSNumber)?.doubleValue ?? 150
    let region = CLCircularRegion(
      center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
      radius: min(radius, manager.maximumRegionMonitoringDistance),
      identifier: WorkPlace.regionId)
    // Beide Richtungen melden: Die Dart-Seite entfernt damit auch eine
    // überholte Frage der Gegenrichtung.
    region.notifyOnEntry = true
    region.notifyOnExit = true
    manager.startMonitoring(for: region)
    return nil
  }

  func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
    if region.identifier == WorkPlace.regionId { event(enter: true) }
  }

  func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
    if region.identifier == WorkPlace.regionId { event(enter: false) }
  }

  func locationManager(
    _ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error
  ) {
    NSLog("AnTaTime: Zone um den Arbeitsort: %@", error.localizedDescription)
  }

  /// Gibt das Ereignis an die Dart-Seite weiter und hält die App dafür kurz
  /// im Hintergrund wach.
  private func event(enter: Bool) {
    let app = UIApplication.shared
    var task = UIBackgroundTaskIdentifier.invalid
    let done = {
      if task != .invalid {
        app.endBackgroundTask(task)
        task = .invalid
      }
    }
    task = app.beginBackgroundTask(withName: "presence", expirationHandler: done)
    guard let channel = channel else {
      runHeadless(enter: enter, done: done)
      return
    }
    channel.invokeMethod("event", arguments: enter) { [weak self] reply in
      // Die App startet gerade erst und hört noch nicht zu.
      if (reply as? NSObject) === FlutterMethodNotImplemented {
        self?.runHeadless(enter: enter, done: done)
      } else {
        done()
      }
    }
  }

  /// Ohne laufende Oberfläche: `presenceBackground` (lib/main.dart) in einer
  /// eigenen Engine ausführen.
  private func runHeadless(enter: Bool, done: @escaping () -> Void) {
    headless?.destroyContext()
    let engine = FlutterEngine(name: "presence", project: nil, allowHeadlessExecution: true)
    engine.run(
      withEntrypoint: "presenceBackground", libraryURI: nil, initialRoute: nil,
      entrypointArgs: [enter ? "enter" : "leave"])
    GeneratedPluginRegistrant.register(with: engine)
    // Das Widget bekommt den Stand nach einem automatischen Start/Stopp.
    if let registrar = engine.registrar(forPlugin: "HomeWidgetChannel") {
      HomeWidgetChannel.register(with: registrar)
    }
    headless = engine
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
      if self?.headless === engine {
        engine.destroyContext()
        self?.headless = nil
      }
      done()
    }
  }
}
