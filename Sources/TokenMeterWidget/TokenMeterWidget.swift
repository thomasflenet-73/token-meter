import TokenMeterKit
import TokenMeterUI
import SwiftUI
import WidgetKit

/// The desktop widget (S-027). It reads the file the app writes
/// (`WidgetSnapshot`) and nothing else: in its sandbox it cannot see the logs.
@main
struct TokenMeterWidgets: WidgetBundle {
    var body: some Widget {
        MapWidget()
    }
}

struct MapWidget: Widget {
    static let kind = "CarteDeChaleur"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: Provider()) { entry in
            EntryView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Carte de chaleur")
        .description("Les dernières semaines de la carte et ce que Claude Code a coûté récemment.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct Provider: TimelineProvider {
    /// The widget reads the file again this often, on top of the app's reloads.
    static let refresh: TimeInterval = 15 * 60

    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, snapshot: Self.read() ?? WidgetSnapshot.sample(now: .now))
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (Entry) -> Void) {
        completion(Entry(date: .now, snapshot: Self.read() ?? WidgetSnapshot.sample(now: .now)))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<Entry>) -> Void) {
        let now = Date.now
        // A second entry tells, without a new read, that the figures got old.
        let entries = [Entry(date: now, snapshot: Self.read()),
                       Entry(date: now.addingTimeInterval(WidgetCard.staleAfter + 60), snapshot: Self.read())]
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(Self.refresh))))
    }

    static func read() -> WidgetSnapshot? {
        WidgetSnapshot.sharedFile.flatMap(WidgetSnapshot.read)
    }
}

struct EntryView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        WidgetCard(snapshot: entry.snapshot, size: family == .systemLarge ? .large : .medium,
                   now: entry.date, vibrant: renderingMode != .fullColor)
    }
}
