import TokenMeterUI
import TokenMeterKit
import SwiftUI

/// The Activité page: the total, the measure, the streaks, the carte de
/// chaleur and its legend (S-004, S-006, S-018), the detail of the clicked
/// day (S-019), and « Mes habitudes » (S-016, S-017), with the reading
/// banner above (S-003).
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
                header(activity)
                    .gridProbe("header", area: "page")
                if usage.loaded, usage.streaks.longest != nil {
                    StatTiles(streaks: usage.streaks, data: activity.data)
                        .gridProbe("streaks", area: "page")
                }
                // The legend belongs to the map: closer to it than the map is to the tiles.
                VStack(alignment: .leading, spacing: Space.sm) {
                    HeatmapView(activity: activity)
                        .gridProbe("map", area: "page")
                    legend
                        .gridProbe("legend", area: "page")
                }
                .padding(.top, Space.sm)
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
            .animation(.default, value: activity.banner)
            .animation(reduceMotion ? nil : .default, value: usage.dayDetail?.day)
            .padding(Space.margin)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .gridArea("page")
        }
        .navigationTitle(SidebarItem.activite.title)
    }

    /// The total on the left, the measure on the right; in a narrow window
    /// the measure goes under the total, so the sentence is never cut.
    private func header(_ activity: ActivityModel) -> some View {
        PageHeader(value: HeatmapText.totalValue(activity.data), caption: HeatmapText.span, dimmed: !activity.data.hasData) {
            measurePicker(activity)
        }
    }

    private func measurePicker(_ activity: ActivityModel) -> some View {
        @Bindable var activity = activity
        return Picker("Mesure", selection: $activity.measure) {
            ForEach(Measure.allCases, id: \.self) { measure in
                Text(measure.title).tag(measure)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Choisir ce que comptent la carte de chaleur et les habitudes")
        .accessibilityLabel("Mesure")
    }

    private var legend: some View {
        HStack(spacing: Space.xs) {
            Spacer(minLength: 0)
            Text("Moins")
            ForEach(HeatmapPalette.levels, id: \.self) { level in
                LegendCase(level: level)
            }
            Text("Plus")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Légende, de moins à plus")
    }
}

/// One swatch of the legend, with the contour of Increase Contrast.
private struct LegendCase: View {
    let level: Int
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        RoundedRectangle(cornerRadius: HeatmapPalette.caseRadius)
            .fill(HeatmapPalette.fill(level: level))
            .overlay {
                if let outline = HeatmapPalette.outline(level: level, contrast: contrast) {
                    RoundedRectangle(cornerRadius: HeatmapPalette.caseRadius).strokeBorder(outline, lineWidth: 1)
                }
            }
            .frame(width: 12, height: 12)
    }
}

/// The tiles above the map: the current streak, the longest one (S-018),
/// the active days of the year and what an active day adds up to on the measure.
private struct StatTiles: View {
    let streaks: Streaks
    let data: HeatmapData

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Space.gutter) {
                current.frame(minWidth: 168)
                longest.frame(minWidth: 168)
                active.frame(minWidth: 168)
                average.frame(minWidth: 168)
            }
            Grid(alignment: .topLeading, horizontalSpacing: Space.gutter, verticalSpacing: Space.gutter) {
                GridRow { current; longest }
                GridRow { active; average }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var current: some View {
        StatTile(title: "Série en cours", value: streaks.current > 0 ? HabitText.days(streaks.current) : "Aucune",
                 detail: streaks.current > 0 ? "d'affilée jusqu'à aujourd'hui" : "ni hier ni aujourd'hui", symbol: "flame")
    }

    private var longest: some View {
        StatTile(title: "Plus longue série", value: streaks.longest.map { HabitText.days($0.length) } ?? "Aucune",
                 detail: streaks.longest.map { HabitText.range($0.first, $0.last) }, symbol: "trophy")
    }

    private var active: some View {
        StatTile(title: "Jours actifs", value: HabitText.days(data.activeDays),
                 detail: "sur les \(HeatmapLayout.windowLength) derniers", symbol: "calendar")
    }

    private var average: some View {
        let days = data.activeDays
        return StatTile(title: "Moyenne par jour actif",
                        value: days > 0 ? HabitText.value(data.total / Double(days), data.measure) : "Aucune",
                        detail: "sur les \(HeatmapLayout.windowLength) derniers jours", symbol: "chart.bar")
    }
}
