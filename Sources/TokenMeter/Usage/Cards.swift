import TokenMeterKit
import TokenMeterUI
import SwiftUI

extension View {
    /// The surface of a card: a quiet fill with a hairline, the same in every
    /// page. Content, so no glass. The inner margin is the same on every side.
    func cardSurface() -> some View {
        modifier(CardSurface())
    }
}

private struct CardSurface: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .padding(Space.card)
            .background(.fill.quaternary, in: .rect(cornerRadius: Radius.card))
            .overlay {
                // Increase Contrast: the edge of a card is seen, not guessed.
                RoundedRectangle(cornerRadius: Radius.card)
                    .strokeBorder(contrast == .increased ? AnyShapeStyle(.secondary) : AnyShapeStyle(.separator.opacity(0.5)))
            }
    }
}

/// A titled card. Every block of Vue d'ensemble, of the Activité page and of
/// a chart is one, so the pages read as a set of panels and not as text on a
/// blank window. The title is on the left, with what the card counts (`note`)
/// in gray after it; a control (`accessory`) is at the right. They go under
/// the title when the card is too narrow.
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
                    HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                        heading(title)
                        noteText
                        Spacer(minLength: 0)
                        accessory
                    }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        heading(title)
                        noteText
                        accessory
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

    @ViewBuilder private var noteText: some View {
        if let note {
            Text(note)
                .font(TextStyle.note)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

/// The rank of a figure, from the loudest.
enum FigureSize { case page, card, mark }

/// A figure as every page writes it: what it covers above, quiet; the figure,
/// loud; one line of detail under, the quietest. The size says its rank: one
/// `.page` figure per page, `.card` for the figure of a card, `.mark` for
/// figures side by side.
struct FigureBlock<Badge: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// "Last 30 Days"
    let title: String
    /// "$16.03"
    let value: String
    var detail: String?
    var size: FigureSize
    var dimmed: Bool
    /// What a click on the figure explains (P-025), nil for a figure that is not an amount.
    var scope: AmountScope?
    @ViewBuilder let badge: Badge

    init(title: String, value: String, detail: String? = nil, size: FigureSize = .card, dimmed: Bool = false, scope: AmountScope? = nil,
         @ViewBuilder badge: () -> Badge = { EmptyView() }) {
        self.title = title
        self.value = value
        self.detail = detail
        self.size = size
        self.dimmed = dimmed
        self.scope = scope
        self.badge = badge()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: size == .page ? 0 : Space.xs) {
            Text(title)
                .font(size == .page ? TextStyle.pagePeriod : TextStyle.note)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            // A figure is never cut: in a narrow card, its badge goes under it.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: size == .page ? Space.md : Space.sm) {
                    figure.fixedSize()
                    badge
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    figure.lineLimit(1).minimumScaleFactor(0.5)
                    badge
                }
            }
            if let detail {
                Text(detail)
                    .font(size == .page ? TextStyle.note : TextStyle.fine)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        // It stands for the title of its card, so VoiceOver finds the card by it.
        .accessibilityAddTraits(size == .mark ? [] : .isHeader)
    }

    private var figure: some View {
        Amount(value, scope)
            .font(font)
            .foregroundStyle(dimmed ? .secondary : .primary)
            .contentTransition(reduceMotion ? .identity : .numericText())
    }

    private var font: Font {
        switch size {
        case .page: TextStyle.pageFigure
        case .card: TextStyle.figure
        case .mark: TextStyle.tileFigure
        }
    }
}

/// The top of a page: its figure, with the choice that changes it at the
/// right. In a narrow window the choice goes under, so nothing is cut.
struct PageHeader<Control: View>: View {
    /// "Last 30 Days"
    let period: String
    /// "$16.03"
    let value: String
    var detail: String?
    var dimmed = false
    /// What a click on the figure explains (P-025), nil for a figure that is not an amount.
    var scope: AmountScope?
    @ViewBuilder let control: Control

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Space.lg) {
                figure.fixedSize()
                Spacer(minLength: Space.lg)
                control
            }
            VStack(alignment: .leading, spacing: Space.md) {
                figure
                control
            }
        }
    }

    private var figure: some View {
        FigureBlock(title: period, value: value, detail: detail, size: .page, dimmed: dimmed, scope: scope)
    }
}

/// The title of a group of cards, with the choice that changes them at the right.
struct SectionHeader<Control: View>: View {
    let title: String
    /// What every card under it covers, said once: « 30 derniers jours ».
    var note: String?
    @ViewBuilder let control: Control

    init(title: String, note: String? = nil, @ViewBuilder control: () -> Control = { EmptyView() }) {
        self.title = title
        self.note = note
        self.control = control()
    }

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
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Text(title)
                .font(TextStyle.section)
            if let note {
                Text(note)
                    .font(TextStyle.note)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// One strip cut in shares, above the lines it sums up (the models, the agents).
struct ShareStrip: View {
    struct Part: Identifiable {
        let id: String
        let color: Color
        let value: Double
    }

    let parts: [Part]

    var body: some View {
        let shown = parts.filter { $0.value > 0 }
        let total = shown.reduce(0) { $0 + $1.value }
        if total > 0 {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(shown) { part in
                        Rectangle()
                            .fill(part.color)
                            .frame(width: max(4, (proxy.size.width - CGFloat(shown.count - 1) * 2) * part.value / total))
                    }
                }
            }
            .frame(height: Space.sm)
            .clipShape(.capsule)
            .accessibilityHidden(true)
        }
    }
}

/// "+12 %" with an arrow: a figure against the same span just before. Gray on
/// purpose: spending more is not good or bad in itself.
struct TrendBadge: View {
    let text: String
    let up: Bool
    /// "compared with the 7 days before"
    let against: String
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Label(text, systemImage: up ? "arrow.up.right" : "arrow.down.right")
            .font(.caption.weight(.medium))
            .monospacedDigit()
            // Increase Contrast darkens the capsule: gray on it would be hard to read.
            .foregroundStyle(contrast == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs)
            .background(.quaternary, in: .capsule)
            .fixedSize()
            .help(Text("\(text) \(against)", comment: "A change, then: compared with the 7 days before"))
            .accessibilityLabel(Text("\(text) \(against)", comment: "A change, then: compared with the 7 days before"))
    }
}

/// One figure alone in its card.
struct StatTile<Badge: View>: View {
    let figure: FigureBlock<Badge>

    init(title: String, value: String, detail: String? = nil, scope: AmountScope? = nil,
         @ViewBuilder badge: () -> Badge = { EmptyView() }) {
        figure = FigureBlock(title: title, value: value, detail: detail, scope: scope, badge: badge)
    }

    var body: some View {
        figure
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .cardSurface()
    }
}
