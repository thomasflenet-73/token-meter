import TokenMeterKit
import SwiftUI

extension View {
    /// The surface of a card: a quiet fill with a hairline, the same in every
    /// page. Content, so no glass. The inner margin is the same on every side.
    func cardSurface() -> some View {
        self
            .padding(Space.card)
            .background(.fill.quaternary, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(.separator.opacity(0.5)) }
    }
}

/// A titled card. Every block of Vue d'ensemble, of the Activité page and of
/// a chart is one, so the pages read as a set of panels and not as text on a
/// blank window. The title is on the left; what the card covers (`note`) or a
/// control (`accessory`) is on the same line at the right, and goes under the
/// title when the card is too narrow.
struct Card<Content: View, Accessory: View>: View {
    let title: String?
    let note: String?
    /// Takes the height it is given, to end level with the card beside it.
    /// False above a table, which takes the rest.
    let fills: Bool
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    init(_ title: String? = nil, note: String? = nil, fills: Bool = true,
         @ViewBuilder accessory: () -> Accessory = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.fills = fills
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            if let title {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.md) {
                        heading(title)
                        Spacer(minLength: Space.md)
                        trailing
                    }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        heading(title)
                        trailing
                    }
                }
            }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        .cardSurface()
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(TextStyle.cardTitle)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var trailing: some View {
        if let note {
            Text(note)
                .font(TextStyle.note)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        accessory
    }
}

/// The line on top of a page: the figure the page adds up to, large, with the
/// words that say over what; a quieter line of detail under it; and the
/// choice that changes it at the right. In a narrow window the choice goes
/// under, so the sentence is never cut.
struct PageHeader<Control: View>: View {
    /// "$16.03"
    let value: String
    /// "over the last 30 days"
    let caption: String
    var detail: String?
    var dimmed = false
    /// What a click on the figure explains (P-025), nil for a figure that is not an amount.
    var scope: AmountScope?
    @ViewBuilder let control: Control

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Space.lg) {
                text.lineLimit(1)
                Spacer(minLength: Space.lg)
                control
            }
            VStack(alignment: .leading, spacing: Space.md) {
                text
                control
            }
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Amount(value, scope)
                    .font(TextStyle.pageValue)
                    .foregroundStyle(dimmed ? .secondary : .primary)
                    .lineLimit(1)
                    .fixedSize()
                Text(caption)
                    .font(TextStyle.pageCaption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .font(TextStyle.note)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The title of a group of cards, with the choice that changes them at the right.
struct SectionHeader<Control: View>: View {
    let title: String
    @ViewBuilder let control: Control

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Space.lg) {
                text
                Spacer(minLength: Space.lg)
                control
            }
            VStack(alignment: .leading, spacing: Space.md) {
                text
                control
            }
        }
    }

    private var text: some View {
        Text(title)
            .font(TextStyle.section)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A thin bar filled to a share of its width: how much one line weighs next
/// to the others.
struct ShareBar: View {
    /// 0 to 1.
    let fraction: Double
    var color: Color = Palette.accent

    static let height: CGFloat = 4

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(.quaternary)
                .overlay(alignment: .leading) {
                    if fraction > 0 {
                        Capsule()
                            .fill(color)
                            .frame(width: max(Self.height, proxy.size.width * min(1, fraction)))
                    }
                }
        }
        .frame(height: Self.height)
        .accessibilityHidden(true)
    }
}

/// "+12 %" with an arrow: a figure against the same span just before. Gray on
/// purpose: spending more is not good or bad in itself.
struct TrendBadge: View {
    let text: String
    let up: Bool
    /// "compared with the 7 days before"
    let against: String

    var body: some View {
        Label(text, systemImage: up ? "arrow.up.right" : "arrow.down.right")
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs)
            .background(.quaternary, in: .capsule)
            .fixedSize()
            .help(Text("\(text) \(against)", comment: "A change, then: compared with the 7 days before"))
            .accessibilityLabel(Text("\(text) \(against)", comment: "A change, then: compared with the 7 days before"))
    }
}

/// One figure in a card: its name above, quiet; the figure, loud; one line of
/// detail under, the quietest. Large for the three figures of Vue d'ensemble,
/// small for the tiles of the Activité page.
struct StatTile<Badge: View>: View {
    let title: String
    let value: String
    var detail: String?
    var symbol: String?
    var large = false
    /// What a click on the figure explains (P-025), nil for a figure that is not an amount.
    var scope: AmountScope?
    @ViewBuilder let badge: Badge

    init(title: String, value: String, detail: String? = nil, symbol: String? = nil, large: Bool = false, scope: AmountScope? = nil,
         @ViewBuilder badge: () -> Badge = { EmptyView() }) {
        self.title = title
        self.value = value
        self.detail = detail
        self.symbol = symbol
        self.large = large
        self.scope = scope
        self.badge = badge()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Label {
                Text(title)
            } icon: {
                if let symbol { Image(systemName: symbol).foregroundStyle(.tint) }
            }
            .font(TextStyle.note)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            VStack(alignment: .leading, spacing: Space.xs) {
                // A figure is never cut: in a narrow tile, its badge goes under it.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                        figure.fixedSize()
                        badge
                    }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        figure.lineLimit(1).minimumScaleFactor(0.6)
                        badge
                    }
                }
                Text(detail ?? " ")
                    .font(TextStyle.fine)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardSurface()
        .accessibilityElement(children: .combine)
    }

    private var figure: some View {
        Amount(value, scope)
            .font(large ? TextStyle.figure : TextStyle.tileFigure)
            .monospacedDigit()
            .contentTransition(.numericText())
    }
}
