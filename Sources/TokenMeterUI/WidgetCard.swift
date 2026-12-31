import TokenMeterKit
import SwiftUI

/// The face of the desktop widgets (S-027), shared by the widgets and the
/// app's snapshot mode, which draws them without WidgetKit.
///
/// Each large one answers one question, with one large figure:
/// - `large`: how much now, and how often? The 24 last hours, the 13 last
///   weeks, then the 7 and 30 last days in small.
/// - `projects`: where does it go? The 30 last days and the three projects
///   that cost the most, each with its share of the total.
/// - `days`: more than usual? Today, and the 14 last days as bars.
///
/// `medium` has the 24 last hours, the 7 last days and the 12 last weeks.
/// `vibrant` is true when the desktop draws the widget without color (another
/// app in front): the levels then become shades of the text color.
public struct WidgetCard: View {
    public enum Size: String, CaseIterable, Sendable { case medium, large, projects, days }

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
    /// Projects in the large widget: more, and none stands out.
    private static let projectCount = 3
    /// The empty part of a bar.
    private static let faint = 0.1
    /// The color that draws the eye: the map's, or the text's without color.
    private var strong: Color { vibrant ? .primary : HeatmapPalette.fill(level: 3) }

    public var body: some View {
        if let snapshot {
            switch size {
            case .medium: medium(snapshot)
            case .large: large(snapshot)
            case .projects: projects(snapshot)
            case .days: days(snapshot)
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
            WeeksGrid(snapshot: snapshot, columns: WidgetSnapshot.mediumColumns, vibrant: vibrant)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
    }

    private func large(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            hero(Text("Last 24 Hours"), snapshot.last24h)
            Spacer(minLength: 8)
            WeeksGrid(snapshot: snapshot, columns: WidgetSnapshot.columns, vibrant: vibrant)
            Spacer(minLength: 8)
            HStack(alignment: .top, spacing: 24) {
                small("Last 7 Days", snapshot.last7Days)
                small("Last 30 Days", snapshot.last30Days)
            }
            footer(snapshot).padding(.top, 8)
        }
    }

    private func projects(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            hero(Text("Last 30 Days"), snapshot.last30Days)
            Spacer(minLength: 8)
            if snapshot.topProjects.isEmpty {
                Text(UsageText.noResponsesShort(.days30))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 20) {
                ForEach(Array(snapshot.topProjects.prefix(Self.projectCount).enumerated()), id: \.offset) { _, project in
                    projectRow(project, total: snapshot.last30Days)
                }
            }
            Spacer(minLength: 8)
            footer(snapshot).padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func projectRow(_ project: WidgetSnapshot.Project, total: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {   // grid: ok a bar sits close under its name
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
            .font(.body)
            GeometryReader { proxy in
                Capsule().fill(Color.primary.opacity(Self.faint))
                Capsule().fill(strong)
                    .frame(width: total > 0 ? proxy.size.width * min(project.cost / total, 1) : 0)
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .combine)
    }

    private func days(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            hero(dayTitle(snapshot), snapshot.days.last ?? 0)
            Spacer(minLength: 16)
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
            .padding(.top, 4)
            footer(snapshot).padding(.top, 8)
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

    /// The one figure of a large widget, read from across the room.
    private func hero(_ title: Text, _ dollars: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(Formats.roundDollars(dollars))
                .font(.system(size: 52, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .combine)
    }

    private func small(_ title: LocalizedStringKey, _ dollars: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Formats.roundDollars(dollars))
                .font(.title3.weight(.medium))
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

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

    private static let rows = HeatmapLayout.rowCount
    /// Gap between cases, as a share of a case's pitch.
    private static let gapShare: CGFloat = 0.2

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Canvas { context, canvasSize in
                let pitch = min(canvasSize.width / (CGFloat(columns) - Self.gapShare), canvasSize.height / (CGFloat(Self.rows) - Self.gapShare))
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
            .aspectRatio((CGFloat(columns) - Self.gapShare) / (CGFloat(Self.rows) - Self.gapShare), contentMode: .fit)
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
                       levels: levels, days: [9.2, 6.1, 14.8, 11.5, 3.4, 0, 12.9, 17.6, 10.2, 15.3, 8.7, 5.5, 16.4, 12.4])
    }
}
