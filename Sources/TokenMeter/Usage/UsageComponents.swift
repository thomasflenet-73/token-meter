import TokenMeterUI
import Charts
import TokenMeterKit
import SwiftUI

/// The period of Projets, Modèles and « Mes habitudes » (S-015): on the title
/// line of what it changes, at the right, on the three pages.
struct PeriodPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var usage = model.usage
        Picker("Period", selection: $usage.period) {
            ForEach(Period.allCases, id: \.self) { period in
                Text(period.title).tag(period)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Choose the period of the projects, the models and the habits")
        .accessibilityLabel("Period")
    }
}

/// A project's name, and its parent folder in gray when another project has
/// the same name (S-012).
struct ProjectName: View {
    let project: ProjectUsage

    var body: some View {
        HStack(spacing: Space.sm) {
            Text(project.name)
                .foregroundStyle(project.path == nil ? .secondary : .primary)
            if let parent = project.parent {
                Text(parent).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .help(help)
    }

    private var help: String {
        guard project.path != nil else { return String(localized: "Responses whose project is not known") }
        // Discreet mode: the path would give the name away (and the account's).
        guard let path = project.shownPath else {
            return String(localized: "Project names are hidden in Discreet Mode", comment: "Help of a project's number in discreet mode")
        }
        return path
    }
}

/// The color of each agent (chapter 6: one color per agent), the same on
/// every page. An agent with no color of its own is gray.
enum AgentColor {
    static func color(_ agent: AgentID) -> Color { UsagePalette.agents[agent] ?? ModelColor.unknown }
}

/// One color per model (every model, never a group « Others »). It comes from
/// the model's place among the models already seen (`SeenModels`), which never
/// changes: neither the period, the filter, nor the cost of the day repaints a
/// model. The legend, the bubble and the table always name it too.
enum ModelColor {
    /// A response whose log names no model.
    static let unknown = Color(light: 0x8A8984, dark: 0x8F8E88)

    static func color(place: Int?) -> Color {
        guard let place else { return unknown }
        return UsagePalette.models[place % UsagePalette.models.count]
    }
}

/// A small dot in a model's color, next to its name.
struct ModelSwatch: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: ChartStyle.swatch, height: ChartStyle.swatch)
            .accessibilityHidden(true)
    }
}

/// A small square in an agent's color, next to its name: agents are square,
/// models are round, so the two never mix when they sit side by side.
struct AgentSwatch: View {
    let agent: AgentID

    var body: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(AgentColor.color(agent))
            .frame(width: ChartStyle.swatch, height: ChartStyle.swatch)
            .accessibilityHidden(true)
    }
}

/// A share in a table: its bar, as wide as the column lets it, then « 56 % ».
struct ShareCell: View {
    /// nil when there is none (no known price): the cell stays empty.
    let share: Double?
    let color: Color

    var body: some View {
        if let share {
            HStack(spacing: Space.sm) {
                ShareBar(fraction: share, color: color, height: ChartStyle.tableBar, least: ChartStyle.tableBar)
                ShareText(text: Formats.percent(share))
            }
        }
    }
}

/// A count in a column whose title says what it counts. VoiceOver reads the
/// cell alone, so it says the unit too: « 185 », read "185 responses".
struct CountCell: View {
    let text: String
    let spoken: String

    static func tokens(_ count: Int, of kind: String? = nil) -> CountCell {
        CountCell(text: Formats.tokenCount(count), spoken: [kind, Formats.tokens(count)].compactMap(\.self).joined(separator: ", "))
    }
    static func responses(_ count: Int) -> CountCell { CountCell(text: Formats.integer(count), spoken: Formats.responses(count)) }
    static func sessions(_ count: Int) -> CountCell { CountCell(text: Formats.integer(count), spoken: HeatmapText.sessions(count)) }

    var body: some View {
        Text(text)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .accessibilityLabel(Text(verbatim: spoken))
    }
}

/// Views one after the other, on as many lines as they need (a long legend).
struct FlowLayout: Layout {
    /// 12 and 4 on the grid, as `Space.md` and `Space.xs` (a layout runs off the main actor).
    var spacing: CGFloat = 12
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = places(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: places.map(\.maxX).max() ?? 0, height: places.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, places(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
        }
    }

    private func places(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, result: [CGRect] = []
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { x = 0; y += line + lineSpacing; line = 0 }
            result.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            line = max(line, size.height)
        }
        return result
    }
}

/// Sizes of the charts' marks (skill dataviz: thin marks, rounded data ends).
enum ChartStyle {
    static let barRadius: CGFloat = 4
    static let swatch: CGFloat = 8
    static let height: CGFloat = 180
    static let smallHeight: CGFloat = 148
    /// A bar fills most of its day or week: thin bars read as noise.
    static let barWidth: MarkDimension = .ratio(0.8)
    /// A table row, taller than the system's so the lines breathe.
    static let rowHeight: CGFloat = 40
    /// A bar in a table row: thick enough to compare from line to line.
    static let tableBar: CGFloat = 8
    /// The horizontal lines behind the bars: hairlines, so the bars come first.
    static let gridLine = StrokeStyle(lineWidth: 0.5)   // grid: ok a hairline, not a spacing
    /// The other bars while one is under the mouse.
    static let dimmed = 0.45

    /// The Mac's calendar: weeks start on the first day of its region.
    static var calendar: Calendar { Lang.current.calendar }

    /// The first day of the week, 1 = Monday … 7 = Sunday.
    static var firstWeekday: Int { Lang.current.firstWeekday }

    /// Midnight at the start of a day, where its bar starts.
    static func date(_ day: DayKey) -> Date {
        calendar.startOfDay(for: day.date(calendar: calendar))
    }

    static func unit(_ bucket: Bucket) -> Calendar.Component { bucket == .day ? .day : .weekOfYear }

    /// The x domain of a chart: from the first bar's start to the end of today's bar.
    static func domain(_ range: ClosedRange<DayKey>, bucket: Bucket) -> ClosedRange<Date> {
        let first = bucket.start(of: range.lowerBound, first: firstWeekday), last = bucket.start(of: range.upperBound, first: firstWeekday)
        let end = calendar.date(byAdding: .day, value: bucket == .day ? 1 : 7, to: date(last))!
        return date(first)...end
    }

    /// The bar a selected date falls in.
    static func bucketStart(of date: Date, bucket: Bucket) -> DayKey {
        bucket.start(of: DayKey(date, calendar: calendar), first: firstWeekday)
    }

    /// False for a date too close to the right end of the chart: its label
    /// would be cut to « … ». The grid line stays. `margin` is the share of the
    /// chart kept free on the right: more for a narrow chart (a project's detail).
    static func labelFits(_ date: Date, in domain: ClosedRange<Date>, margin: Double = 0.08) -> Bool {
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        return domain.upperBound.timeIntervalSince(date) >= span * margin
    }

    /// "Nov 3", "3 nov." under a bar.
    static func axisLabel(_ date: Date) -> String {
        Formats.shortDayMonth(DayKey(date, calendar: calendar))
    }

    /// "$5", "$12" on the y axis; cents only when a step has some ("$2.50").
    static func axisDollars(_ value: Double) -> String {
        let cents = (value * 100).rounded()
        guard cents.truncatingRemainder(dividingBy: 100) == 0 else { return Formats.dollars(value) }
        return value.formatted(.currency(code: "USD").presentation(.narrow).precision(.fractionLength(0)).locale(Lang.current.locale))
    }
}

/// A floating label over a chart, for the bar under the mouse.
struct ChartBubble<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) { content }
            .font(.callout)
            .monospacedDigit()
            .fixedSize()
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: Space.sm))
            .overlay { RoundedRectangle(cornerRadius: Space.sm).strokeBorder(.separator) }
            .shadow(radius: Space.sm, y: 2)
    }
}
