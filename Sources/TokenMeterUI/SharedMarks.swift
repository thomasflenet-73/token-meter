import SwiftUI

/// The marks the app and the widgets both draw.

/// A bar filled to a share of its width: how much one line weighs next to the others.
public struct ShareBar: View {
    let fraction: Double
    let color: Color
    let track: Color
    let height: CGFloat
    let least: CGFloat

    /// `fraction`: 0 to 1. `least`: the narrowest fill of a share above 0, so
    /// a tiny one is still seen; the widgets draw it to scale.
    public init(fraction: Double, color: Color, track: Color = Color.primary.opacity(0.1), height: CGFloat = 4, least: CGFloat = 0) {
        self.fraction = fraction
        self.color = color
        self.track = track
        self.height = height
        self.least = least
    }

    public var body: some View {
        GeometryReader { proxy in
            Capsule().fill(track)
            if fraction > 0 {
                Capsule().fill(color)
                    .frame(width: max(least, proxy.size.width * min(1, fraction)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// "Less ▢▢▢▢▢ More": what the colors of the map say. `vibrant`: see `WidgetCard`.
public struct MapLegend: View {
    let vibrant: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    public init(vibrant: Bool = false) { self.vibrant = vibrant }

    public var body: some View {
        HStack(spacing: 4) {
            Text("Less", comment: "Legend of the heatmap: Less … More")
            HStack(spacing: 2) {   // grid: ok the gap between the map's own cases
                ForEach(Array(HeatmapPalette.levels), id: \.self) { level in
                    RoundedRectangle(cornerRadius: HeatmapPalette.caseRadius)
                        .fill(HeatmapPalette.widgetFill(level: level, vibrant: vibrant, contrast: contrast))
                        .overlay {
                            if !vibrant, let outline = HeatmapPalette.outline(level: level, contrast: contrast) {
                                RoundedRectangle(cornerRadius: HeatmapPalette.caseRadius).strokeBorder(outline, lineWidth: 1)
                            }
                        }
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

/// What a case of the map is, beside its legend.
public struct SquareMeaning: View {
    public init() {}

    public var body: some View {
        Text("One square per day", comment: "Under a heatmap, beside its legend from Less to More")
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }
}
