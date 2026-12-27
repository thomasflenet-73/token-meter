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

/// The color of each model in the charts, the table and a project's detail.
/// The color of each agent (chapter 6: one color per agent). System colors
/// for now, simple and apart; the final palette is chosen at
/// ticket 10. This is the only place to change them, next to the models' colors.
enum AgentColor {
    static func color(_ agent: AgentID) -> Color {
        switch agent {
        case .claudeCode: .orange
        case .codex: .teal
        case .testAgent: .indigo
        default: .gray
        }
    }
}

/// One color per model (every model, not families): the eight
/// hues of the dataviz reference palette, in its order, go to the eight
/// models that cost the most since the beginning; any other model is gray.
/// The rank is taken over all time, so changing the period never repaints a
/// model. Validated with the dataviz palette checks (light on #ECECEC, dark on
/// #262626): neighbors stay apart, color-blind eyes included. Four light
/// colors sit under 3:1 on the window: the legend, the bubble and the table
/// name every model.
enum ModelColor {
    static let slots: [Color] = [
        Color(light: 0x2A78D6, dark: 0x3987E5),   // blue
        Color(light: 0xEB6834, dark: 0xD95926),   // orange
        Color(light: 0x1BAF7A, dark: 0x199E70),   // aqua
        Color(light: 0xEDA100, dark: 0xC98500),   // yellow
        Color(light: 0xE87BA4, dark: 0xD55181),   // magenta
        Color(light: 0x008300, dark: 0x0CA30C),   // green
        Color(light: 0x6250D6, dark: 0x9085E9),   // violet
        Color(light: 0xE34948, dark: 0xE66767),   // red
    ]
    /// Models past the eighth, and models with no price.
    static let other = Color(light: 0x8A8984, dark: 0x8F8E88)

    /// The slot of every priced model, by cost over all time: 0 is the most expensive.
    static func slots(_ allTime: [ModelUsage]) -> [String: Int] {
        var result: [String: Int] = [:]
        for (index, model) in allTime.filter(\.hasPrice).sorted(by: { $0.cost > $1.cost }).enumerated() {
            result[model.id] = index
        }
        return result
    }

    static func color(slot: Int?) -> Color {
        guard let slot, slots.indices.contains(slot) else { return other }
        return slots[slot]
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

/// Sizes of the charts' marks (skill dataviz: thin marks, rounded data ends).
enum ChartStyle {
    static let barRadius: CGFloat = 4
    static let swatch: CGFloat = 8
    static let height: CGFloat = 180
    static let smallHeight: CGFloat = 148
    /// A bar fills most of its day or week: thin bars read as noise.
    static let barWidth: MarkDimension = .ratio(0.8)
    /// A table row, a little taller than the system's so the lines breathe.
    static let rowHeight: CGFloat = 32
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
