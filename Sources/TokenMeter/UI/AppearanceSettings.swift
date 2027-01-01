import TokenMeterUI
import SwiftUI

/// Réglages > Apparence: the accent color. Light and dark mode follow the Mac.
struct AppearanceSettings: View {
    @Bindable private var store = ThemeStore.shared

    var body: some View {
        Section {
            HeatmapPreview()
                .padding(.vertical, Space.xs)
            LabeledContent("Accent Color") {
                VStack(alignment: .trailing, spacing: Space.xs) {
                    HStack(spacing: Space.sm) {
                        ForEach(Theme.all) { theme in
                            AccentSwatch(theme: theme, selected: store.theme.id == theme.id) {
                                store.themeID = theme.id
                            }
                        }
                    }
                    Text(store.theme.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } footer: {
            Text("The heatmap keeps its raspberry color, whatever the accent color.")
        }
    }
}

/// The carte de chaleur palette in miniature, with its legend. The map keeps
/// its raspberry whatever the accent: the accent shows in the selected dot.
private struct HeatmapPreview: View {
    @Environment(\.colorSchemeContrast) private var contrast
    private let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    /// 5 rows of 14 weeks, levels 0 to 4, fixed so the picture never changes.
    private let rows = [
        "00120013200412", "01230024310031", "00013402100240",
        "10024301201342", "00104012003124",
    ].map { $0.compactMap { Int(String($0)) } }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(rows.indices, id: \.self) { row in
                    HStack(spacing: Space.xs) {
                        ForEach(rows[row].indices, id: \.self) { column in
                            cell(rows[row][column])
                        }
                    }
                }
            }
            HStack(spacing: Space.xs) {
                Text("Less", comment: "Legend of the heatmap: Less … More").font(.caption).foregroundStyle(.secondary)
                ForEach(HeatmapPalette.levels, id: \.self) { cell($0) }
                Text("More", comment: "Legend of the heatmap: Less … More").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: shape)
        .overlay(shape.strokeBorder(.separator, lineWidth: 1))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of the heatmap colors, from Less to More")
    }

    private func cell(_ level: Int) -> some View {
        let box = RoundedRectangle(cornerRadius: HeatmapPalette.caseRadius, style: .continuous)
        return box.fill(HeatmapPalette.fill(level: level, contrast: contrast))
            .overlay { if let line = HeatmapPalette.outline(level: level, contrast: contrast) { box.strokeBorder(line, lineWidth: 1) } }
            .frame(width: 16, height: 16)
    }
}

/// One color dot, like the accent row in System Settings.
private struct AccentSwatch: View {
    let theme: Theme
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Circle()
                .fill(fill)
                .frame(width: 16, height: 16)
                .overlay {
                    if selected {
                        Circle().fill(theme.onAccent).frame(width: 6, height: 6) // grid: ok
                    }
                }
                .overlay(Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(theme.name)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var fill: AnyShapeStyle {
        if let tint = theme.tint {
            AnyShapeStyle(tint)
        } else {
            AnyShapeStyle(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .pink, .red],
                                          center: .center))
        }
    }
}
