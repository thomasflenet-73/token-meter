import TokenMeterUI
import TokenMeterKit
import SwiftUI

/// The Activité page: one card with the total, the measure, the carte de
/// chaleur, its legend and the streaks (S-004, S-006, S-018); the detail of
/// the clicked day (S-019); « Mes habitudes » (S-016, S-017); with the
/// reading banner above (S-003).
struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let activity = model.activity
        let usage = model.usage
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                if activity.banner != .hidden {
                    ReadingBanner(activity: activity)
                        .gridProbe("banner", area: "page")
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
                summary(activity, usage)
                    .gridProbe("summary", area: "page")
                if let detail = usage.dayDetail {
                    DayPanel(detail: detail)
                        .gridProbe("day", area: "page")
                        .transition(.opacity)
                }
                if usage.loaded {
                    HabitsView()
                        .padding(.top, Space.xl)
                        .gridProbe("habits", area: "page")
                }
            }
            .animation(reduceMotion ? nil : .default, value: activity.banner)
            .animation(reduceMotion ? nil : .default, value: usage.dayDetail?.day)
            .padding(Space.margin)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .gridArea("page")
        }
        .navigationTitle(SidebarItem.activite.title)
    }

    /// The year in one card: its total, the map it is the total of, and the
    /// four marks read from the same days.
    private func summary(_ activity: ActivityModel, _ usage: UsageModel) -> some View {
        Card(fills: false) {
            VStack(alignment: .leading, spacing: Space.lg) {
                PageHeader(period: UsageText.lastDaysTitle(HeatmapLayout.windowLength), value: HeatmapText.totalValue(activity.data), dimmed: !activity.data.hasData,
                           scope: activity.measure == .dollars && activity.data.activeDays > 0 ? usage.yearScope : nil) {
                    measurePicker(activity)
                }
                .gridProbe("header", area: "summary")
                // The legend belongs to the map: closer to it than to anything else.
                VStack(alignment: .leading, spacing: Space.sm) {
                    HeatmapView(activity: activity)
                    MapFootnote(columns: activity.data.layout.columns)
                }
                .gridProbe("map", area: "summary")
                // Over the marks: the bubble of a case of the last row hangs below it.
                .zIndex(1)
                if usage.loaded, usage.streaks.longest != nil {
                    VStack(alignment: .leading, spacing: Space.lg) {
                        Divider()
                        YearMarks(streaks: usage.streaks, data: activity.data)
                    }
                    .gridProbe("streaks", area: "summary")
                }
            }
            .gridArea("summary", inset: 0)
        }
    }

    private func measurePicker(_ activity: ActivityModel) -> some View {
        @Bindable var activity = activity
        return Picker("Measure", selection: $activity.measure) {
            ForEach(Measure.allCases, id: \.self) { measure in
                Text(measure.title).tag(measure)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Choose what the heatmap and the habits count")
        .accessibilityLabel("Measure")
    }
}

/// Under a map: what a case is, and what its color says. As wide as the map,
/// which stops growing in a large window, so the legend ends with its cases.
struct MapFootnote: View {
    let columns: Int
    /// Under the day labels too, when the cases alone are too narrow for the words.
    var underLabels = false
    @State private var available: CGFloat = 0

    var body: some View {
        let labels = HeatmapGeometry.labelWidth + Space.sm
        let cases = HeatmapGeometry(available: max(available - labels, 0), columns: columns).gridWidth
        HStack(spacing: Space.sm) {
            SquareMeaning()
            Spacer(minLength: 0)
            MapLegend().fixedSize()
        }
        .frame(maxWidth: underLabels ? labels + cases : cases)
        .padding(.leading, underLabels ? 0 : labels)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
    }
}

/// Under the map: the current streak, the longest one (S-018), the active
/// days of the year and what an active day adds up to on the measure.
private struct YearMarks: View {
    @Environment(AppModel.self) private var model
    let streaks: Streaks
    let data: HeatmapData

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Space.gutter) {
                Group { current; longest; active; average }
                    .frame(minWidth: 160, maxWidth: .infinity, alignment: .topLeading)
            }
            Grid(alignment: .topLeading, horizontalSpacing: Space.gutter, verticalSpacing: Space.lg) {
                GridRow { current; longest }
                GridRow { active; average }
            }
        }
    }

    private var none: String { String(localized: "None", comment: "No streak: the value of a tile") }

    private var current: some View {
        mark(String(localized: "Current Streak", comment: "Tile above the heatmap"),
             streaks.current > 0 ? HabitText.days(streaks.current) : none,
             streaks.current > 0 ? String(localized: "in a row up to today", comment: "Under the current streak: 12 days in a row up to today")
                 : String(localized: "not yesterday or today", comment: "Under a current streak of none"))
    }

    private var longest: some View {
        mark(String(localized: "Longest Streak", comment: "Tile above the heatmap"),
             streaks.longest.map { HabitText.days($0.length) } ?? none,
             streaks.longest.map { HabitText.range($0.first, $0.last) })
    }

    private var active: some View {
        mark(String(localized: "Active Days", comment: "Tile above the heatmap"), HabitText.days(data.activeDays), HeatmapText.span())
    }

    private var average: some View {
        let days = data.activeDays
        return mark(String(localized: "Average per Active Day", comment: "Tile above the heatmap"),
                    days > 0 ? HabitText.value(data.total / Double(days), data.measure) : none, HeatmapText.span(),
                    scope: data.measure == .dollars && days > 0 ? model.usage.yearScope.averaged() : nil)
    }

    private func mark(_ title: String, _ value: String, _ detail: String?, scope: AmountScope? = nil) -> some View {
        FigureBlock(title: title, value: value, detail: detail, size: .mark, scope: scope)
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
