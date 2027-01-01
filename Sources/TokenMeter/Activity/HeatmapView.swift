import TokenMeterUI
import TokenMeterKit
import SwiftUI

/// Where everything of the map sits, in points. One pitch (case plus gap) for
/// both directions, whole points so the cases stay sharp.
struct HeatmapGeometry {
    static let labelWidth: CGFloat = 28
    static let monthBand: CGFloat = 20
    static let gap: CGFloat = 3
    static let minPitch: CGFloat = 12
    static let maxPitch: CGFloat = 20

    let pitch: CGFloat
    let columns: Int
    var cell: CGFloat { pitch - Self.gap }
    var gridWidth: CGFloat { CGFloat(columns) * pitch - Self.gap }
    var gridHeight: CGFloat { Self.monthBand + CGFloat(HeatmapLayout.rowCount) * pitch - Self.gap }

    /// The pitch that fills `available` points of width, within limits.
    init(available: CGFloat, columns: Int = HeatmapLayout.columnCount) {
        self.columns = columns
        let fit = ((available + Self.gap) / CGFloat(columns)).rounded(.down)
        pitch = min(max(fit, Self.minPitch), Self.maxPitch)
    }

    func rect(column: Int, row: Int) -> CGRect {
        CGRect(x: CGFloat(column) * pitch, y: Self.monthBand + CGFloat(row) * pitch, width: cell, height: cell)
    }

    /// The case under a point of the grid, nil in a gap or outside.
    func cell(at point: CGPoint) -> (column: Int, row: Int)? {
        let column = Int((point.x / pitch).rounded(.down)), row = Int(((point.y - Self.monthBand) / pitch).rounded(.down))
        guard point.y >= Self.monthBand, (0..<columns).contains(column),
              (0..<HeatmapLayout.rowCount).contains(row),
              rect(column: column, row: row).insetBy(dx: -Self.gap / 2, dy: -Self.gap / 2).contains(point) else { return nil }
        return (column, row)
    }
}

/// What a carte de chaleur needs: its cases, and the case under the mouse or
/// the keyboard. The Activité page (`ActivityModel`) and the 12 weeks of Vue
/// d'ensemble (`MiniMapModel`) each have one.
protocol HeatmapSource: AnyObject {
    var data: HeatmapData { get }
    var hoverDay: DayKey? { get set }
    var focusDay: DayKey? { get set }
    var bubbleDismissed: Bool { get set }
    /// The day whose detail is open (S-019); always nil on the small map.
    var selectedDay: DayKey? { get }
    func toggleDetail(_ day: DayKey)
    func closeDetail()
    func sentence(for day: DayKey) -> String
}

/// The carte de chaleur (S-004): 371 cases drawn in one Canvas, the bubble
/// of S-005 drawn over it. It is one accessibility element: a label, the
/// sentence of the current case as its value, and the arrows as actions.
struct HeatmapView: View {
    let activity: any HeatmapSource
    /// False for the 12 weeks of Vue d'ensemble: a small map that the mouse
    /// reads, which must not take the keyboard when the page opens.
    var takesKeyboard = true

    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var focused: Bool
    @State private var available: CGFloat = 0
    @State private var scrollX: CGFloat = 0
    @State private var scroll = ScrollPosition()
    @State private var bubbleSize: CGSize = .zero

    private var data: HeatmapData { activity.data }
    private var geometry: HeatmapGeometry {
        HeatmapGeometry(available: max(available - HeatmapGeometry.labelWidth - Space.sm, 0), columns: data.layout.columns)
    }

    var body: some View {
        let geometry = geometry
        HStack(alignment: .top, spacing: Space.sm) {
            dayLabels(geometry)
            ScrollView(.horizontal) {
                grid(geometry)
                    .frame(width: geometry.gridWidth, height: geometry.gridHeight)
            }
            // No wider than the map itself, so a very wide window leaves it on the left.
            .frame(maxWidth: geometry.gridWidth)
            .scrollPosition($scroll)
            .defaultScrollAnchor(.trailing)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, new in
                scrollX = new
            }
        }
        // Measured at the full width of the page, not at the width of the map.
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: geometry.gridHeight, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            available = width
            // Too narrow for the whole year: stay on today, at the right.
            if HeatmapGeometry(available: max(width - HeatmapGeometry.labelWidth - Space.sm, 0), columns: data.layout.columns).gridWidth
                > width - HeatmapGeometry.labelWidth - Space.sm {
                scroll.scrollTo(edge: .trailing)
            }
        }
        .overlay(alignment: .topLeading) { bubble(geometry) }
        .zIndex(1)
    }

    // MARK: Drawing

    private func dayLabels(_ geometry: HeatmapGeometry) -> some View {
        Canvas { context, _ in
            // Monday, Wednesday and Friday, wherever the week starts.
            for row in 0..<HeatmapLayout.rowCount where [1, 3, 5].contains(data.layout.weekday(ofRow: row)) {
                let text = Text(Formats.weekdayShort(data.layout.weekday(ofRow: row))).font(.caption).foregroundStyle(.secondary)
                let rect = geometry.rect(column: 0, row: row)
                context.draw(context.resolve(text), at: CGPoint(x: 0, y: rect.midY), anchor: .leading)
            }
        }
        .frame(width: HeatmapGeometry.labelWidth, height: geometry.gridHeight)
        .accessibilityHidden(true)
    }

    private func grid(_ geometry: HeatmapGeometry) -> some View {
        let shown = shownDay
        let ringed = focused ? activity.focusDay : nil
        return Canvas { context, _ in
            for label in data.layout.monthLabels {
                let text = Text(Formats.monthShort(label.month)).font(.caption).foregroundStyle(.secondary)
                // A label near the right edge ends at the edge instead of running past it.
                let nearEdge = label.column >= data.layout.columns - 2
                context.draw(context.resolve(text),
                             at: CGPoint(x: nearEdge ? geometry.gridWidth : CGFloat(label.column) * geometry.pitch, y: 0),
                             anchor: nearEdge ? .topTrailing : .topLeading)
            }
            for column in 0..<data.layout.columns {
                for row in 0..<HeatmapLayout.rowCount {
                    guard let level = data.level(column: column, row: row) else { continue }
                    let path = Path(roundedRect: geometry.rect(column: column, row: row), cornerRadius: HeatmapPalette.caseRadius)
                    context.fill(path, with: .color(HeatmapPalette.fill(level: level, contrast: contrast)))
                    if let outline = HeatmapPalette.outline(level: level, contrast: contrast) {
                        context.stroke(path, with: .color(outline), lineWidth: 1)
                    }
                }
            }
            // The case whose detail is open, the case the bubble talks about, and the one the keyboard is on.
            if takesKeyboard, let day = activity.selectedDay, day != shown, let place = data.layout.place(of: day) {
                let rect = geometry.rect(column: place.column, row: place.row).insetBy(dx: -1, dy: -1)
                context.stroke(Path(roundedRect: rect, cornerRadius: HeatmapPalette.caseRadius + 1), with: .color(.primary), lineWidth: 2)
            }
            if let day = shown, let place = data.layout.place(of: day) {
                let rect = geometry.rect(column: place.column, row: place.row).insetBy(dx: -1, dy: -1)
                context.stroke(Path(roundedRect: rect, cornerRadius: HeatmapPalette.caseRadius + 1), with: .color(.primary), lineWidth: 2)
            }
            if let day = ringed, let place = data.layout.place(of: day) {
                let rect = geometry.rect(column: place.column, row: place.row).insetBy(dx: -2, dy: -2)
                context.stroke(Path(roundedRect: rect, cornerRadius: HeatmapPalette.caseRadius + 2), with: .color(Palette.accent), lineWidth: 2)
            }
        }
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                let day = geometry.cell(at: point).flatMap { data.layout.day(column: $0.column, row: $0.row) }
                if day != activity.hoverDay { activity.hoverDay = day }
                if day != nil { activity.bubbleDismissed = false }
            case .ended:
                activity.hoverDay = nil
            }
        }
        .onTapGesture { point in
            // The Activité map opens the detail of the clicked day (S-019), the small map explains its
            // amount (P-025); a gap does nothing.
            guard let cell = geometry.cell(at: point),
                  let day = data.layout.day(column: cell.column, row: cell.row) else { return }
            if takesKeyboard { activity.focusDay = day }
            activity.toggleDetail(day)
        }
        .focusable(takesKeyboard)
        .focused($focused)
        .focusEffectDisabled()
        .onChange(of: focused) { _, isFocused in
            if isFocused { activity.focusDay = activity.focusDay ?? data.layout.today; activity.bubbleDismissed = false }
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            switch press.key {
            case .leftArrow: move(column: -1, row: 0, geometry)
            case .rightArrow: move(column: 1, row: 0, geometry)
            case .upArrow: move(column: 0, row: -1, geometry)
            default: move(column: 0, row: 1, geometry)
            }
            return .handled
        }
        .onKeyPress(keys: [.return, .space]) { _ in
            activity.toggleDetail(activity.focusDay ?? data.layout.today)
            return .handled
        }
        .onKeyPress(.escape) {
            if activity.selectedDay != nil {
                activity.closeDetail()
                return .handled
            }
            guard bubbleDay != nil else { return .ignored }
            activity.bubbleDismissed = true
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Activity heatmap")
        .accessibilityValue(activity.sentence(for: activity.focusDay ?? data.layout.today))
        .accessibilityAdjustableAction { direction in
            step(direction == .increment ? 1 : -1, geometry)
        }
        .accessibilityAction(named: "Next Day") { step(1, geometry) }
        .accessibilityAction(named: "Previous Day") { step(-1, geometry) }
        .accessibilityAction(named: "Next Week") { move(column: 1, row: 0, geometry) }
        .accessibilityAction(named: "Previous Week") { move(column: -1, row: 0, geometry) }
        .accessibilityAction(named: "Show Day Detail") {
            activity.toggleDetail(activity.focusDay ?? data.layout.today)
        }
    }

    // MARK: Keyboard

    private func move(column: Int, row: Int, _ geometry: HeatmapGeometry) {
        let from = activity.focusDay ?? data.layout.today
        guard let place = data.layout.place(of: from),
              let target = data.layout.day(column: place.column + column, row: place.row + row) else { return }
        focus(target, geometry)
    }

    /// One day forward or back, in reading order of the days.
    private func step(_ delta: Int, _ geometry: HeatmapGeometry) {
        let days = data.layout.days
        let from = activity.focusDay ?? data.layout.today
        guard let index = days.firstIndex(of: from), days.indices.contains(index + delta) else { return }
        focus(days[index + delta], geometry)
    }

    private func focus(_ day: DayKey, _ geometry: HeatmapGeometry) {
        activity.focusDay = day
        activity.hoverDay = nil
        activity.bubbleDismissed = false
        // Keep the case in view when the map scrolls.
        guard let place = data.layout.place(of: day) else { return }
        let rect = geometry.rect(column: place.column, row: place.row)
        let viewport = max(available - HeatmapGeometry.labelWidth - Space.sm, 0)
        if rect.minX < scrollX { scroll.scrollTo(x: rect.minX) }
        else if rect.maxX > scrollX + viewport { scroll.scrollTo(x: rect.maxX - viewport) }
    }

    // MARK: The bubble (S-005)

    /// The day the mouse is on, else the day the keyboard is on.
    private var shownDay: DayKey? { bubbleDay }
    private var bubbleDay: DayKey? {
        guard !activity.bubbleDismissed else { return nil }
        return activity.hoverDay ?? (focused ? activity.focusDay : nil)
    }

    /// Drawn in this view, over the map, so it never moves the layout. Above
    /// the case, kept inside the width of the map.
    @ViewBuilder
    private func bubble(_ geometry: HeatmapGeometry) -> some View {
        if let day = bubbleDay, let place = data.layout.place(of: day) {
            let rect = geometry.rect(column: place.column, row: place.row)
            let originX = HeatmapGeometry.labelWidth + Space.sm
            let centerX = originX + rect.midX - scrollX
            let x = min(max(centerX - bubbleSize.width / 2, 0), max(available - bubbleSize.width, 0))
            // Above the case; below it when there is no room above inside the map's area.
            let above = rect.minY - bubbleSize.height - Space.xs
            let y = above >= 0 ? above : rect.maxY + Space.xs
            Text(activity.sentence(for: day))
                .font(.callout)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.sm)
                .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: Space.sm))
                .overlay { RoundedRectangle(cornerRadius: Space.sm).strokeBorder(.separator) }
                .shadow(radius: Space.sm, y: 2)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { bubbleSize = $0 }
                .opacity(bubbleSize == .zero ? 0 : 1)
                .offset(x: x, y: y)   // grid: ok a floating bubble placed over the map, never in the layout
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
