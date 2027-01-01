import TokenMeterKit
import TokenMeterUI
import SwiftUI
import WidgetKit

/// The desktop widgets (S-027), one per question (`WidgetCard`). They read the file the app writes
/// (`WidgetSnapshot`) and nothing else: in their sandbox they cannot see the logs.
@main
struct TokenMeterWidgets: WidgetBundle {
    var body: some Widget {
        MapWidget()
        ProjectsWidget()
        DaysWidget()
    }
}

struct MapWidget: Widget {
    static let kind = "CarteDeChaleur"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: Provider()) { entry in
            EntryView(entry: entry, topic: .map)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Heatmap")
        .description("What the last weeks cost, with one square per day.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct ProjectsWidget: Widget {
    static let kind = "ProjetsLesPlusChers"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: Provider()) { entry in
            EntryView(entry: entry, topic: .projects)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Projects")
        .description("What the last 30 days cost, and the three projects that cost the most.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct DaysWidget: Widget {
    static let kind = "JourParJour"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: Provider()) { entry in
            EntryView(entry: entry, topic: .days)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Day by Day")
        .description("What today costs, next to the last two weeks.")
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
        WidgetSnapshot.read(from: WidgetSnapshot.sharedFile)
    }
}

struct EntryView: View {
    let entry: Entry
    let topic: WidgetCard.Topic
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        WidgetCard(snapshot: entry.snapshot, topic: topic, size: family == .systemLarge ? .large : .medium,
                   now: entry.date, vibrant: renderingMode != .fullColor)
    }
}
