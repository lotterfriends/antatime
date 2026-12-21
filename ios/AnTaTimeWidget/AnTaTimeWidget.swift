import SwiftUI
import UIKit
import WidgetKit

/// Widgets auf dem Startbildschirm: die Arbeitszeit von heute und ein Knopf
/// für Start/Pause (ab iOS 17; davor öffnet ein Tipp die App) – und eins nur
/// mit der Arbeitszeit, ohne Knopf (ab iOS 16 auch auf dem Sperrbildschirm).
///
/// Den Stand schreibt die App nach jeder Änderung in die App Group
/// (HomeWidgetChannel.swift, lib/home_widget.dart); von dort rechnet das
/// Widget selbst weiter – live, solange die Zeit läuft, und um Mitternacht
/// beginnt „Heute“ neu.
///
/// An einem freien Tag (Wochenende, Feiertag, Urlaub …), an dem nichts
/// erfasst ist und keine Arbeitszeit läuft, zeigen beide statt Zeit und
/// Knopf ein Bild, den Namen des Tags und einen Gruß ([FreeDayView]).
@main
struct AnTaTimeWidgetBundle: WidgetBundle {
  var body: some Widget {
    TrackingWidget()
    TimeOnlyWidget()
  }
}

/// Stand aus der App (siehe `homeWidgetSnapshot` in lib/home_widget.dart).
struct TrackingSnapshot {
  let at: Date
  let worked: TimeInterval
  let running: Bool
  let since: Date?
  let standstill: TimeInterval
  /// Freie Tage ab dem Stand, nach Tag (`yyyy-MM-dd`).
  let freeDays: [String: FreeDay]

  /// Ist der Tag von [date] laut App frei?
  func freeDay(on date: Date) -> FreeDay? {
    freeDays[FreeDay.key.string(from: date)]
  }

  static func load() -> TrackingSnapshot? {
    guard
      let json = UserDefaults(suiteName: HomeWidgetShared.appGroup)?
        .string(forKey: HomeWidgetShared.snapshotKey),
      let data = json.data(using: .utf8),
      let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      let at = (o["at"] as? NSNumber)?.doubleValue
    else { return nil }
    func date(_ key: String) -> Date? {
      (o[key] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
    }
    return TrackingSnapshot(
      at: Date(timeIntervalSince1970: at / 1000),
      worked: ((o["worked"] as? NSNumber)?.doubleValue ?? 0) / 1000,
      running: (o["running"] as? Bool) ?? false,
      since: date("since"),
      standstill: ((o["standstill"] as? NSNumber)?.doubleValue ?? 0) / 1000,
      freeDays: ((o["freeDays"] as? [String: Any]) ?? [:]).compactMapValues {
        (value: Any) -> FreeDay? in
        guard let d = value as? [String: Any], let label = d["label"] as? String else { return nil }
        return FreeDay(
          kind: d["kind"] as? String ?? "weekend", label: label, wish: d["wish"] as? String ?? "")
      })
  }
}

/// Freier Tag (siehe `FreeDay` in lib/free_day.dart).
struct FreeDay {
  /// `weekend`, `holiday`, `vacation`, `sick`, `overtime` oder `other`.
  let kind: String
  /// „Wochenende“, Name des Feiertags, „Urlaub“ …
  let label: String
  /// Gruß darunter, z. B. „Schönen Urlaub!“.
  let wish: String

  /// Schlüssel der Tage im Stand, wie `dayKey` in lib/models.dart.
  static let key: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.calendar = Calendar(identifier: .gregorian)
    f.dateFormat = "yyyy-MM-dd"
    return f
  }()

  /// SF Symbol zur Art des Tags – möglichst wie das Bild in der App.
  var symbol: String {
    switch kind {
    case "holiday":
      if #available(iOS 17.0, *) { return "party.popper" }
      return "sparkles"
    case "vacation":
      if #available(iOS 16.0, *) { return "beach.umbrella" }
      return "sun.max"
    case "sick": return "bandage"
    case "overtime": return "hourglass"
    case "other": return "calendar.badge.minus"
    default:
      if #available(iOS 16.0, *) { return "sofa" }
      return "cup.and.saucer"
    }
  }
}

struct TrackingEntry: TimelineEntry {
  let date: Date
  let running: Bool
  /// Heute gearbeitet, Stand [date].
  let worked: TimeInterval
  /// Zählt die Zeit ab [date] live weiter?
  let counting: Bool
  /// Beginn der laufenden Arbeitszeit bzw. der Pause.
  let since: Date?
  /// Hat die App schon einen Stand geschrieben?
  let available: Bool
  /// Freier Tag ohne Buchung: statt Zeit und Knopf [FreeDayView].
  var free: FreeDay? = nil

  static let preview = TrackingEntry(
    date: Date(), running: true, worked: 4 * 3600 + 25 * 60, counting: false,
    since: Date().addingTimeInterval(-90 * 60), available: true)
}

struct TrackingProvider: TimelineProvider {
  func placeholder(in context: Context) -> TrackingEntry { .preview }

  func getSnapshot(in context: Context, completion: @escaping (TrackingEntry) -> Void) {
    if context.isPreview, TrackingSnapshot.load() == nil {
      completion(.preview)
    } else {
      completion(entries(now: Date()).first ?? .preview)
    }
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<TrackingEntry>) -> Void) {
    completion(Timeline(entries: entries(now: Date()), policy: .atEnd))
  }

  /// Jetzt, ggf. das Ende eines Stillstands (fehlende Pause wird gerade
  /// abgezogen) und Mitternacht – dazwischen zählt `Text(_:style: .timer)`.
  private func entries(now: Date) -> [TrackingEntry] {
    let calendar = Calendar.current
    let midnight = calendar.startOfDay(for: now).addingTimeInterval(24 * 3600)
    let nextMidnight = calendar.nextDate(
      after: now, matching: DateComponents(hour: 0, minute: 0, second: 0),
      matchingPolicy: .nextTime) ?? midnight
    guard let s = TrackingSnapshot.load() else {
      return [
        TrackingEntry(
          date: now, running: false, worked: 0, counting: false, since: nil, available: false)
      ]
    }
    let sameDay = calendar.isDate(s.at, inSameDayAs: now)
    let growsFrom = s.at.addingTimeInterval(s.standstill)

    /// Heute gearbeitet um [t] (nur für Zeitpunkte ab dem Stand).
    func worked(at t: Date) -> TimeInterval {
      guard calendar.isDate(s.at, inSameDayAs: t) else {
        // Ein neuer Tag: Läuft die Zeit noch, zählt sie ab Mitternacht.
        return s.running ? t.timeIntervalSince(calendar.startOfDay(for: t)) : 0
      }
      guard s.running else { return s.worked }
      return s.worked + max(0, t.timeIntervalSince(growsFrom))
    }

    // Heute schon etwas erfasst? (`since` ist das Ende der letzten
    // Arbeitszeit von heute.) Läuft eine, gilt der Tag ohnehin als gebucht.
    let booked = s.running || (sameDay && (s.worked > 0 || s.since != nil))
    var result = [
      TrackingEntry(
        date: now, running: s.running, worked: worked(at: now),
        counting: s.running && (!sameDay || now >= growsFrom),
        // Die Pause von gestern ist heute kein Thema mehr.
        since: sameDay || s.running ? s.since : nil, available: true,
        free: booked ? nil : s.freeDay(on: now))
    ]
    if s.running && sameDay && growsFrom > now && growsFrom < nextMidnight {
      result.append(
        TrackingEntry(
          date: growsFrom, running: true, worked: worked(at: growsFrom), counting: true,
          since: s.since, available: true))
    }
    result.append(
      TrackingEntry(
        date: nextMidnight, running: s.running, worked: 0, counting: s.running,
        since: s.running ? s.since : nil, available: true,
        // Neuer Tag: frei, solange keine Arbeitszeit über Mitternacht läuft.
        free: s.running ? nil : s.freeDay(on: nextMidnight)))
    return result
  }
}

struct TrackingWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: HomeWidgetShared.kind, provider: TrackingProvider()) { entry in
      TrackingWidgetView(entry: entry)
    }
    .configurationDisplayName("Arbeitszeit")
    .description("Arbeitszeit von heute mit Start/Pause")
    .supportedFamilies([.systemSmall])
  }
}

/// Akzentfarbe der App (#00796B, Seed-Farbe in lib/main.dart).
private let accent = Color(red: 0, green: 0x79 / 255, blue: 0x6B / 255)

struct TrackingWidgetView: View {
  let entry: TrackingEntry

  var body: some View {
    if let free = entry.free {
      FreeDayView(free: free)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetBackground()
    } else {
      tracking
    }
  }

  private var tracking: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text("Heute")
        .font(.caption)
        .foregroundColor(.secondary)
      TodayTime(entry: entry)
        .font(.system(size: 28, weight: .bold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(status)
        .font(.caption2)
        .foregroundColor(.secondary)
        .lineLimit(1)
      Spacer(minLength: 0)
      HStack {
        Spacer()
        button
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .widgetBackground()
  }

  private var status: String {
    guard entry.available else { return "App einmal öffnen" }
    let since = entry.since.map { Self.clock.string(from: $0) }
    if entry.running { return since.map { "Läuft seit \($0)" } ?? "Läuft" }
    return since.map { "Pause seit \($0)" } ?? "Bereit"
  }

  @ViewBuilder private var button: some View {
    let symbol = Image(systemName: entry.running ? "pause.fill" : "play.fill")
      .font(.system(size: 18, weight: .bold))
      .foregroundColor(.white)
      .frame(width: 44, height: 44)
      .background(Circle().fill(accent))
    if #available(iOS 17.0, *) {
      Button(intent: ToggleTrackingIntent()) { symbol }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.running ? "Pause" : "Start")
    } else {
      // Ohne interaktive Widgets öffnet ein Tipp die App.
      symbol.accessibilityHidden(true)
    }
  }

  private static let clock: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "de_DE")
    f.dateFormat = "H:mm"
    return f
  }()
}

/// Arbeitszeit von heute: läuft sie, zählt `Text(_:style: .timer)` live
/// weiter, sonst fester Text.
struct TodayTime: View {
  let entry: TrackingEntry
  var alignment: TextAlignment = .leading

  var body: some View {
    if entry.counting {
      Text(entry.date.addingTimeInterval(-entry.worked), style: .timer)
        .multilineTextAlignment(alignment)
    } else {
      Text(Self.format(entry.worked))
    }
  }

  /// „H:MM:SS“ wie die laufende Uhr.
  static func format(_ interval: TimeInterval) -> String {
    let total = max(0, Int(interval))
    return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
  }
}

/// Nur die Arbeitszeit von heute, ohne Knopf und ohne Zustand; ein Tipp
/// öffnet die App. Gleicher Stand und gleiche Zeitleiste wie
/// [TrackingWidget], ab iOS 16 auch auf dem Sperrbildschirm.
struct TimeOnlyWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: HomeWidgetShared.timeKind, provider: TrackingProvider()) { entry in
      TimeOnlyWidgetView(entry: entry)
    }
    .configurationDisplayName("Arbeitszeit (nur Zeit)")
    .description("Nur die Arbeitszeit von heute, ohne Knopf")
    .supportedFamilies(Self.families)
  }

  private static var families: [WidgetFamily] {
    if #available(iOS 16.0, *) {
      return [.systemSmall, .accessoryRectangular, .accessoryInline]
    }
    return [.systemSmall]
  }
}

struct TimeOnlyWidgetView: View {
  let entry: TrackingEntry
  @Environment(\.widgetFamily) private var family

  var body: some View {
    if let free = entry.free {
      freeDay(free)
    } else if !entry.available {
      Text("App einmal öffnen")
        .font(.caption)
        .foregroundColor(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetBackground(clear: isAccessory)
    } else if isAccessory {
      // Sperrbildschirm: Schrift und Farbe gibt das System vor.
      TodayTime(entry: entry, alignment: .center)
        .font(.system(.title2, design: .rounded).weight(.bold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetBackground(clear: true)
    } else {
      TodayTime(entry: entry, alignment: .center)
        .font(.system(size: 34, weight: .bold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetBackground()
    }
  }

  /// Freier Tag: auf dem Startbildschirm Bild und Name, auf dem
  /// Sperrbildschirm nur Symbol und Name.
  @ViewBuilder private func freeDay(_ free: FreeDay) -> some View {
    if family == .systemSmall {
      FreeDayView(free: free, compact: true)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetBackground()
    } else if isInline {
      Label(free.label, systemImage: free.symbol)
        .widgetBackground(clear: true)
    } else {
      HStack(spacing: 6) {
        Image(systemName: free.symbol)
          .font(.title3)
        Text(free.label)
          .font(.headline)
          .lineLimit(2)
          .minimumScaleFactor(0.7)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .widgetBackground(clear: true)
    }
  }

  private var isInline: Bool {
    if #available(iOS 16.0, *) { return family == .accessoryInline }
    return false
  }

  private var isAccessory: Bool {
    switch family {
    case .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge: return false
    default: return true
    }
  }
}

/// Freier Tag ohne Buchung: Bild, Name des Tags und (außer [compact]) ein
/// Gruß – statt Zeit und Start-Knopf. Ein Tipp öffnet die App.
struct FreeDayView: View {
  let free: FreeDay
  var compact = false

  var body: some View {
    VStack(alignment: compact ? .center : .leading, spacing: 4) {
      Image(systemName: free.symbol)
        .font(.system(size: compact ? 30 : 34, weight: .regular))
        .foregroundColor(accent)
        .accessibilityHidden(true)
      if !compact { Spacer(minLength: 0) }
      Text(free.label)
        .font(.system(size: compact ? 17 : 20, weight: .bold, design: .rounded))
        .lineLimit(2)
        .minimumScaleFactor(0.6)
        .multilineTextAlignment(compact ? .center : .leading)
      if !compact && !free.wish.isEmpty {
        Text(free.wish)
          .font(.caption)
          .foregroundColor(.secondary)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
    }
  }
}

private extension View {
  /// Ab iOS 17 verlangt WidgetKit den Hintergrund über `containerBackground`.
  /// [clear] für den Sperrbildschirm, wo das System den Hintergrund stellt.
  @ViewBuilder func widgetBackground(clear: Bool = false) -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(for: .widget) { clear ? Color.clear : Color(.systemBackground) }
    } else if clear {
      self
    } else {
      padding().background(Color(.systemBackground))
    }
  }
}
