import TokenMeterKit
import SwiftUI

/// The face of the desktop widgets (S-027), shared by the widgets and the
/// app's snapshot mode, which draws them without WidgetKit.
///
/// Each topic answers one question, with one large figure, in two sizes:
/// - `map`: how much, and on which days? The 13 last weeks (12 in medium):
///   their cost, and a case per day whose color says what it cost. The figure
///   is always the sum of the cases shown.
/// - `projects`: where does it go? The 30 last days and the three projects
///   that cost the most, each with its share of the total.
/// - `days`: more than usual? Today, and the 14 last days as bars.
///
/// Large: the figure above the drawing. Medium: beside it.
///
/// `vibrant` is true when the desktop draws the widget without color (another
/// app in front): the levels then become shades of the text color.
public struct WidgetCard: View {
    public enum Topic: String, CaseIterable, Sendable { case map, projects, days }
    public enum Size: String, CaseIterable, Sendable { case medium, large }

    let snapshot: WidgetSnapshot?
    let topic: Topic
    let size: Size
    let now: Date
    let vibrant: Bool

    public init(snapshot: WidgetSnapshot?, topic: Topic, size: Size, now: Date, vibrant: Bool = false) {
        self.snapshot = snapshot
        self.topic = topic
        self.size = size
        self.now = now
        self.vibrant = vibrant
    }

    /// After this long without a new file, the card says when it was last updated.
    nonisolated public static let staleAfter: TimeInterval = 30 * 60

    /// Width of the figure beside a medium widget's drawing.
    private static let mediumFiguresWidth: CGFloat = 108
    /// Projects shown: more, and none stands out.
    private static let projectCount = 3
    /// The empty part of a bar.
    private static let faint = 0.1
    /// The color that draws the eye: the map's, or the text's without color.
    private var strong: Color { vibrant ? .primary : HeatmapPalette.fill(level: 3) }

    public var body: some View {
        if let snapshot {
            switch size {
            case .medium:
                HStack(alignment: .top, spacing: 16) {
                    mediumFigure(snapshot)
                        .frame(width: Self.mediumFiguresWidth, alignment: .leading)
                    mediumDrawing(snapshot)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            case .large:
                switch topic {
                case .map: map(snapshot)
                case .projects: projects(snapshot)
                case .days: days(snapshot)
                }
            }
        } else {
            empty
        }
    }

    // MARK: Medium

    private func mediumFigure(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                title(snapshot)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                amount(cost(snapshot), size: 32)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            if topic == .map {
                squareMeaning
                MapLegend(vibrant: vibrant)
            }
            footer(snapshot).padding(.top, 4)
        }
    }

    @ViewBuilder
    private func mediumDrawing(_ snapshot: WidgetSnapshot) -> some View {
        switch topic {
        case .map: WeeksGrid(snapshot: snapshot, columns: weeks, vibrant: vibrant)
        case .projects: projectList(snapshot)
        case .days: dayChart(snapshot)
        }
    }

    // MARK: Large

    private func map(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            hero(snapshot)
            Spacer(minLength: 8)
            WeeksGrid(snapshot: snapshot, columns: weeks, vibrant: vibrant)
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                squareMeaning
                Spacer(minLength: 8)
                MapLegend(vibrant: vibrant)
            }
            footer(snapshot).padding(.top, 8)
        }
    }

    private func projects(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            hero(snapshot)
            Spacer(minLength: 8)
            projectList(snapshot)
            Spacer(minLength: 8)
            footer(snapshot).padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func days(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            hero(snapshot)
            Spacer(minLength: 16)
            dayChart(snapshot)
            footer(snapshot).padding(.top, 8)
        }
    }

    // MARK: The figure

    /// Weeks on the map.
    private var weeks: Int { size == .medium ? WidgetSnapshot.mediumColumns : WidgetSnapshot.columns }

    /// The one figure of the topic, and what it covers.
    private func cost(_ snapshot: WidgetSnapshot) -> Double {
        switch topic {
        case .map: snapshot.cost(ofLastWeeks: weeks)
        case .projects: snapshot.last30Days
        case .days: snapshot.days.last ?? 0
        }
    }

    private func title(_ snapshot: WidgetSnapshot) -> Text {
        switch topic {
        case .map: Text("Last \(weeks) Weeks", comment: "Above the cost of the weeks the widget’s heatmap shows")
        case .projects: Text("Last 30 Days")
        case .days: dayTitle(snapshot)
        }
    }

    private var squareMeaning: some View {
        Text("One square per day", comment: "Under the widget’s heatmap, beside its legend from Less to More")
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    private func projectList(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: size == .medium ? 16 : 20) {
            if snapshot.topProjects.isEmpty {
                Text(UsageText.noResponsesShort(.days30))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(snapshot.topProjects.prefix(Self.projectCount).enumerated()), id: \.offset) { _, project in
                projectRow(project, total: snapshot.last30Days)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func projectRow(_ project: WidgetSnapshot.Project, total: Double) -> some View {
        VStack(alignment: .leading, spacing: size == .medium ? 4 : 6) {   // grid: ok a bar sits close under its name
            HStack(spacing: 8) {
                Text(project.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                // Two projects with the same name: the folder that tells them apart, not its whole path.
                if let parent = project.parent {
                    Text((parent as NSString).lastPathComponent)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(Formats.roundDollars(project.cost))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            .font(size == .medium ? .callout : .body)
            GeometryReader { proxy in
                Capsule().fill(Color.primary.opacity(Self.faint))
                Capsule().fill(strong)
                    .frame(width: total > 0 ? proxy.size.width * min(project.cost / total, 1) : 0)
            }
            .frame(height: size == .medium ? 6 : 8)   // grid: ok a thinner bar in the smaller widget
        }
        .accessibilityElement(children: .combine)
    }

    private func dayChart(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            DayBars(days: snapshot.days, last: strong, others: Color.primary.opacity(vibrant ? 0.3 : 0.16))
            HStack {
                if let first = snapshot.todayKey?.adding(days: 1 - snapshot.days.count) {
                    Text(Formats.shortDayMonth(first))
                }
                Spacer()
                dayTitle(snapshot)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    /// "Today", or the day of the figures when the file is from another day.
    private func dayTitle(_ snapshot: WidgetSnapshot) -> Text {
        guard let day = snapshot.todayKey, day != DayKey(now) else {
            return Text("Today", comment: "Above the cost of the day, and under its bar, in a widget")
        }
        return Text(Formats.shortDayMonth(day))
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

    /// The figure of a large widget, read from across the room.
    private func hero(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title(snapshot)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            amount(cost(snapshot), size: 52)
        }
        .accessibilityElement(children: .combine)
    }

    private func amount(_ dollars: Double, size: CGFloat) -> some View {
        Text(Formats.roundDollars(dollars))
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .contentTransition(.numericText())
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

    private static let rows = HeatmapLayout.rowCount
    /// Columns a month's name needs before the next one.
    private static let labelColumns = 3
    /// Gap between cases, as a share of a case's pitch.
    private static let gapShare: CGFloat = 0.2

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { proxy in
                let pitch = proxy.size.width / (CGFloat(columns) - Self.gapShare)
                ForEach(monthLabels, id: \.column) { label in
                    // A name near the right edge ends at the edge instead of running past it.
                    let nearEdge = label.column >= columns - 2
                    Text(Formats.monthShort(label.month))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .frame(width: nearEdge ? proxy.size.width : nil, alignment: .trailing)
                        .offset(x: nearEdge ? 0 : CGFloat(label.column) * pitch)   // grid: ok a month label sits over its column
                }
            }
            .frame(height: 12)
            .accessibilityHidden(true)
            Canvas { context, canvasSize in
                let pitch = min(canvasSize.width / (CGFloat(columns) - Self.gapShare), canvasSize.height / (CGFloat(Self.rows) - Self.gapShare))
                let side = pitch * (1 - Self.gapShare)
                for column in 0..<columns {
                    for row in 0..<Self.rows {
                        let level = snapshot.level(column: column, row: row, of: columns)
                        guard level >= 0 else { continue }
                        let rect = CGRect(x: CGFloat(column) * pitch, y: CGFloat(row) * pitch, width: side, height: side)
                        let shape = Path(roundedRect: rect, cornerRadius: min(HeatmapPalette.caseRadius, side / 4))
                        context.fill(shape, with: .color(HeatmapPalette.widgetFill(level: level, vibrant: vibrant)))
                    }
                }
            }
            .aspectRatio((CGFloat(columns) - Self.gapShare) / (CGFloat(Self.rows) - Self.gapShare), contentMode: .fit)
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Heatmap of the last \(columns) weeks"))
    }

    /// The months, without a name that would run into the next one.
    private var monthLabels: [HeatmapLayout.MonthLabel] {
        guard let today = snapshot.todayKey else { return [] }
        var kept: [HeatmapLayout.MonthLabel] = []
        for label in HeatmapLayout(today: today, columns: columns).monthLabels {
            if let last = kept.last, min(label.column, columns - 2) - last.column < Self.labelColumns { continue }
            kept.append(label)
        }
        return kept
    }
}

/// "Less ▢▢▢▢▢ More": what the colors of the map say, as on the Activité page.
struct MapLegend: View {
    let vibrant: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text("Less", comment: "Legend of the heatmap: Less … More")
            HStack(spacing: 2) {   // grid: ok the gap between the map's own cases
                ForEach(Array(HeatmapPalette.levels), id: \.self) { level in
                    RoundedRectangle(cornerRadius: HeatmapPalette.caseRadius)
                        .fill(HeatmapPalette.widgetFill(level: level, vibrant: vibrant))
                        .frame(width: 8, height: 8)
                }
            }
            Text("More", comment: "Legend of the heatmap: Less … More")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Legend, from less to more"))
    }
}

extension HeatmapPalette {
    /// Without color (another app in front), five steps of the text color.
    static func widgetFill(level: Int, vibrant: Bool) -> Color {
        guard vibrant else { return fill(level: level) }
        let opacities: [Double] = [0.1, 0.3, 0.5, 0.75, 1]
        return Color.primary.opacity(opacities[min(max(level, 0), 4)])
    }
}

/// One bar per day, the last one in color, tall as its share of the dearest day.
struct DayBars: View {
    let days: [Double]
    let last: Color
    let others: Color

    var body: some View {
        Canvas { context, size in
            guard let top = days.max(), top > 0 else { return }
            let pitch = size.width / (CGFloat(days.count) - Self.gapShare)
            let width = pitch * (1 - Self.gapShare)
            for (index, cost) in days.enumerated() where cost > 0 {
                // A day that cost something always shows.
                let height = max(size.height * cost / top, 2)
                let rect = CGRect(x: CGFloat(index) * pitch, y: size.height - height, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: min(4, height / 2)),
                             with: .color(index == days.count - 1 ? last : others))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Cost of each of the last \(days.count) days"))
    }

    /// Gap between bars, as a share of a bar's pitch.
    private static let gapShare: CGFloat = 0.28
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
                       levels: levels, weeks: [52.4, 61.9, 38.2, 74.6, 55.1, 80.3, 49.7, 66.8, 91.5, 58, 77.2, 84.9, 86.15],
                       days: [9.2, 6.1, 14.8, 11.5, 3.4, 0, 12.9, 17.6, 10.2, 15.3, 8.7, 5.5, 16.4, 12.4])
    }
}
