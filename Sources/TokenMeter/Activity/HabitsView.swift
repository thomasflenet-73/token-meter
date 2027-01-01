import Charts
import TokenMeterKit
import SwiftUI

/// « Mes habitudes », under the map: the busiest hours (S-016) and the
/// busiest days of the week (S-017), over the period of Projets and Modèles,
/// on the measure of the map.
struct HabitsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let usage = model.usage
        let measure = model.activity.measure
        VStack(alignment: .leading, spacing: Space.lg) {
            SectionHeader(title: String(localized: "My Habits", comment: "Section under the heatmap")) { PeriodPicker() }
            if usage.hasHabits {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Space.gutter) { charts(usage, measure) }
                    VStack(alignment: .leading, spacing: Space.gutter) { charts(usage, measure) }
                }
            } else {
                Text(UsageText.noResponses(usage.period))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func charts(_ usage: UsageModel, _ measure: Measure) -> some View {
        // P-025: a bar is an amount in dollars only.
        let scope = measure == .dollars ? usage.scope() : nil
        HabitChart(
            title: String(localized: "Busiest Hours", comment: "Chart title"),
            subtitle: HabitText.hoursSubtitle(measure),
            bars: usage.hours.map { hour in
                HabitChart.Bar(id: hour.hour, label: Formats.hour(hour.hour), value: hour.totals.value(measure),
                               sentence: HabitText.hour(hour, measure),
                               scope: hour.totals.responses > 0 ? scope?.with(hour: hour.hour) : nil)
            },
            axisLabels: stride(from: 0, to: 24, by: 3).map { Formats.hour($0) },
            measure: measure, period: usage.period)
        HabitChart(
            title: String(localized: "Busiest Days", comment: "Chart title"),
            subtitle: HabitText.weekdaysSubtitle(measure),
            bars: usage.weekdays.map { day in
                HabitChart.Bar(id: day.weekday, label: Formats.weekdayShort(day.weekday), value: day.average(measure),
                               sentence: HabitText.weekday(day, measure),
                               scope: day.activeDays > 0 ? scope?.with(weekday: day.weekday) : nil)
            },
            axisLabels: nil,
            measure: measure, period: usage.period)
    }
}

/// One bar chart of « Mes habitudes », with the sentence of the bar under the mouse.
private struct HabitChart: View {
    struct Bar: Identifiable {
        var id: Int
        var label: String
        var value: Double
        /// What the bubble and VoiceOver say.
        var sentence: String
        /// What a click on it explains.
        var scope: AmountScope?
    }

    let title: String
    let subtitle: String
    let bars: [Bar]
    /// The labels under the x axis, nil for every bar.
    let axisLabels: [String]?
    let measure: Measure
    /// Said by the choice above the two charts; only VoiceOver hears it here.
    let period: Period

    @State private var hovered: String?

    var body: some View {
        Card(title, note: subtitle) {
            Chart {
                ForEach(bars) { bar in
                    BarMark(x: .value("Time", bar.label), y: .value("Value", bar.value), width: ChartStyle.barWidth)
                        .foregroundStyle(Palette.accent.opacity(hovered == nil || hovered == bar.label ? 1 : ChartStyle.dimmed))
                        .cornerRadius(ChartStyle.barRadius)
                }
                if let hovered, let bar = bars.first(where: { $0.label == hovered }) {
                    RuleMark(x: .value("Time", bar.label))
                        .foregroundStyle(.clear)
                        .annotation(position: .top, spacing: 0,
                                    overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            ChartBubble { Text(bar.sentence) }
                        }
                }
            }
            .chartXSelection(value: $hovered)
            .chartXAxis {
                AxisMarks(values: axisLabels ?? bars.map(\.label)) { value in
                    // Whole, never cut: "12 AM" under the first bar has little room on its left.
                    AxisValueLabel { if let label = value.as(String.self) { Text(label).fixedSize() } }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: ChartStyle.gridLine)
                    AxisValueLabel { if let number = value.as(Double.self) { Text(axisText(number)).fixedSize() } }
                }
            }
            .frame(height: ChartStyle.smallHeight)
            .explainsBars(hovered: hovered, spoken: bars.filter { $0.value > 0 }.map { bar in
                SpokenBar(text: bar.sentence, scope: bar.scope)
            }) { label in bars.first { $0.label == label }?.scope }
            .accessibilityLabel(Text(verbatim: [title, subtitle, UsageText.span(period)].joined(separator: ", ")))
            .accessibilityValue(bars.filter { $0.value > 0 }.map(\.sentence).joined(separator: ", "))
        }
        .frame(minWidth: 320, maxWidth: .infinity, alignment: .leading)
    }

    /// "$5", "12.3K", "40" on the y axis.
    private func axisText(_ value: Double) -> String {
        switch measure {
        case .dollars: ChartStyle.axisDollars(value)
        case .tokens: Formats.tokenCount(Int(value.rounded()))
        case .responses: Formats.integer(Int(value.rounded()))
        }
    }
}
