import TokenMeterKit
import SwiftUI

/// The face of the desktop widget (S-027), shared by the widget and the
/// app's snapshot mode, which draws it without WidgetKit.
///
/// Medium: the 24 last hours, the 7 last days and the 12 last weeks. Large:
/// the 24 last hours, the 7 and 30 last days, the 26 last weeks with their
/// months, and up to five projects that cost the most in 30 days, as on
/// Vue d'ensemble. `vibrant` is true when the desktop draws the widget
/// without color (another app in front): the levels then become shades of
/// the text color, which read without the oranges.
public struct WidgetCard: View {
    public enum Size: String, CaseIterable, Sendable { case medium, large }

    let snapshot: WidgetSnapshot?
    let size: Size
    let now: Date
    let vibrant: Bool

    public init(snapshot: WidgetSnapshot?, size: Size, now: Date, vibrant: Bool = false) {
        self.snapshot = snapshot
        self.size = size
        self.now = now
        self.vibrant = vibrant
    }

    /// After this long without a new file, the card says when it was last updated.
    nonisolated public static let staleAfter: TimeInterval = 30 * 60

    /// Width of the figures beside the medium widget's map.
    private static let mediumFiguresWidth: CGFloat = 104

    public var body: some View {
        if let snapshot {
            switch size {
            case .medium: medium(snapshot)
            case .large: large(snapshot)
            }
        } else {
            empty
        }
    }

    // MARK: Sizes

    private func medium(_ snapshot: WidgetSnapshot) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                figure("Last 24 Hours", snapshot.last24h)
                figure("Last 7 Days", snapshot.last7Days)
                Spacer(minLength: 0)
                footer(snapshot)
            }
            .frame(width: Self.mediumFiguresWidth, alignment: .leading)
            WeeksGrid(snapshot: snapshot, columns: WidgetSnapshot.mediumColumns, vibrant: vibrant, months: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
    }

    private func large(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                figure("Last 24 Hours", snapshot.last24h)
                figure("Last 7 Days", snapshot.last7Days)
                figure("Last 30 Days", snapshot.last30Days)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Last \(WidgetSnapshot.columns) Weeks", comment: "Title of the widget’s heatmap")
                    .font(.headline)
                WeeksGrid(snapshot: snapshot, columns: WidgetSnapshot.columns, vibrant: vibrant, months: true)
            }
            // As many projects as the height allows: five, or fewer when the
            // « À jour à » line takes its place at the bottom.
            ViewThatFits(in: .vertical) {
                topProjects(snapshot, count: 5)
                topProjects(snapshot, count: 4)
                topProjects(snapshot, count: 3)
            }
            Spacer(minLength: 0)
            footer(snapshot)
        }
    }

    private func topProjects(_ snapshot: WidgetSnapshot, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Most Expensive Projects, Last 30 Days", comment: "Title in the large widget")
                .font(.headline)
            if snapshot.topProjects.isEmpty {
                Text(UsageText.noResponsesShort(.days30))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(snapshot.topProjects.prefix(count).enumerated()), id: \.offset) { _, project in
                HStack(spacing: 8) {
                    Text(project.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let parent = project.parent {
                        Text(parent)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(Formats.dollars(project.cost))
                        .monospacedDigit()
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Token Meter", systemImage: "square.grid.3x3.fill")
                .font(.headline)
            Text("The widget fills in as soon as Token Meter has read the logs. Open Token Meter once.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Parts

    private func figure(_ title: LocalizedStringKey, _ dollars: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(Formats.dollars(dollars))
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Nothing while the file is fresh; when it was last updated otherwise,
    /// so a figure from a closed Token Meter never passes for today's.
    @ViewBuilder
    private func footer(_ snapshot: WidgetSnapshot) -> some View {
        if let text = Self.staleText(updatedAt: snapshot.updatedAt, now: now) {
            Text(text)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    /// "Up to date at 2:10 PM" the same day, "Up to date on Dec 1" before; nil while fresh.
    nonisolated public static func staleText(updatedAt: Date, now: Date, lang: Lang = .current) -> String? {
        guard now.timeIntervalSince(updatedAt) > staleAfter else { return nil }
        if lang.calendar.isDate(updatedAt, inSameDayAs: now) {
            let time = Formats.clock(updatedAt, lang: lang)
            return lang.text("Up to date at \(time)", comment: "When the figures were last read; the hole is a time")
        }
        let day = Formats.shortDayMonth(DayKey(updatedAt, calendar: lang.calendar), lang: lang)
        return lang.text("Up to date on \(day)", comment: "When the widget’s figures were last read; the hole is a day and a month")
    }
}

/// The weeks of the map: one column per week, the first day of the week on top, today in the
/// last column. Cases are as large as the space allows, square.
struct WeeksGrid: View {
    let snapshot: WidgetSnapshot
    let columns: Int
    let vibrant: Bool
    let months: Bool

    private static let rows = HeatmapLayout.rowCount
    /// Gap between cases, as a share of a case's pitch.
    private static let gapShare: CGFloat = 0.2

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if months, let labels = monthLabels {
                GeometryReader { proxy in
                    let pitch = proxy.size.width / CGFloat(columns)
                    ForEach(labels, id: \.column) { label in
                        Text(Formats.monthShort(label.month))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize()
                            .offset(x: CGFloat(label.column) * pitch)   // grid: ok a month label sits over its column
                    }
                }
                .frame(height: 12)
            }
            Canvas { context, canvasSize in
                let pitch = min(canvasSize.width / CGFloat(columns), canvasSize.height / CGFloat(Self.rows))
                let side = pitch * (1 - Self.gapShare)
                for column in 0..<columns {
                    for row in 0..<Self.rows {
                        let level = snapshot.level(column: column, row: row, of: columns)
                        guard level >= 0 else { continue }
                        let rect = CGRect(x: CGFloat(column) * pitch, y: CGFloat(row) * pitch, width: side, height: side)
                        let shape = Path(roundedRect: rect, cornerRadius: min(HeatmapPalette.caseRadius, side / 4))
                        context.fill(shape, with: .color(color(level)))
                    }
                }
            }
            .aspectRatio(CGFloat(columns) / CGFloat(Self.rows), contentMode: .fit)
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Heatmap of the last \(columns) weeks"))
    }

    private func color(_ level: Int) -> Color {
        guard vibrant else { return HeatmapPalette.fill(level: level) }
        // Without color, five steps of the text color.
        let opacities: [Double] = [0.1, 0.3, 0.5, 0.75, 1]
        return Color.primary.opacity(opacities[min(max(level, 0), 4)])
    }

    private var monthLabels: [HeatmapLayout.MonthLabel]? {
        guard let today = snapshot.todayKey else { return nil }
        // A label needs about three columns; one closer to the edge would be cut.
        return HeatmapLayout(today: today, columns: columns).monthLabels.filter { $0.column <= columns - 3 }
    }
}

public extension WidgetSnapshot {
    /// What the widget gallery shows before Token Meter wrote its first file:
    /// made-up figures, the same every time.
    static func sample(now: Date, calendar: Calendar = Lang.current.calendar) -> WidgetSnapshot {
        let layout = HeatmapLayout(today: DayKey(now, calendar: calendar), columns: columns, calendar: calendar)
        var seed: UInt32 = 7
        let levels = (0..<(columns * HeatmapLayout.rowCount)).map { index -> Int in
            seed = seed &* 1_103_515_245 &+ 12_345
            guard layout.day(column: index / HeatmapLayout.rowCount, row: index % HeatmapLayout.rowCount) != nil else { return -1 }
            return Int((seed >> 16) % 5)
        }
        return WidgetSnapshot(updatedAt: now, today: layout.today.description, last24h: 12.4, last7Days: 86.15, last30Days: 342.8,
                       topProjects: [Project(name: "Agenda", cost: 128.4), Project(name: "Site", cost: 74.1), Project(name: "Notes", cost: 31.95)],
                       levels: levels)
    }
}
