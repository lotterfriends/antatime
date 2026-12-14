import SwiftUI
import UIKit
import WidgetKit

/// Widget auf dem Startbildschirm: die Arbeitszeit von heute und ein Knopf
/// für Start/Pause (ab iOS 17; davor öffnet ein Tipp die App).
///
/// Den Stand schreibt die App nach jeder Änderung in die App Group
/// (HomeWidgetChannel.swift, lib/home_widget.dart); von dort rechnet das
/// Widget selbst weiter – live, solange die Zeit läuft, und um Mitternacht
/// beginnt „Heute“ neu.
@main
struct AnTaTimeWidgetBundle: WidgetBundle {
  var body: some Widget {
    TrackingWidget()
  }
}

/// Stand aus der App (siehe `homeWidgetSnapshot` in lib/home_widget.dart).
struct TrackingSnapshot {
  let at: Date
  let worked: TimeInterval
  let running: Bool
  let since: Date?
  let standstill: TimeInterval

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
      standstill: ((o["standstill"] as? NSNumber)?.doubleValue ?? 0) / 1000)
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

    var result = [
      TrackingEntry(
        date: now, running: s.running, worked: worked(at: now),
        counting: s.running && (!sameDay || now >= growsFrom),
        // Die Pause von gestern ist heute kein Thema mehr.
        since: sameDay || s.running ? s.since : nil, available: true)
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
        since: s.running ? s.since : nil, available: true))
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
    VStack(alignment: .leading, spacing: 2) {
      Text("Heute")
        .font(.caption)
        .foregroundColor(.secondary)
      time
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

  @ViewBuilder private var time: some View {
    if entry.counting {
      Text(entry.date.addingTimeInterval(-entry.worked), style: .timer)
        .multilineTextAlignment(.leading)
    } else {
      Text(Self.format(entry.worked))
    }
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

  /// „H:MM:SS“ wie die laufende Uhr.
  private static func format(_ interval: TimeInterval) -> String {
    let total = max(0, Int(interval))
    return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
  }
}

private extension View {
  /// Ab iOS 17 verlangt WidgetKit den Hintergrund über `containerBackground`.
  @ViewBuilder func widgetBackground() -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(for: .widget) { Color(.systemBackground) }
    } else {
      padding().background(Color(.systemBackground))
    }
  }
}
