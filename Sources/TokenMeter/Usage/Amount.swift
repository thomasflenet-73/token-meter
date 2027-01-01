import Charts
import SwiftUI
import TokenMeterKit

/// The sheet on the main window: one at a time.
enum MainSheet: Identifiable, Hashable {
    /// Help > Report a Problem (P-035).
    case report
    /// « D'où vient ce chiffre ? » (P-025).
    case origin(AmountScope)
    /// The first launch (P-020).
    case welcome

    var id: Self { self }
}

extension AppModel {
    /// Opens the panel that explains an amount. Nothing happens over the
    /// problem report or the welcome: one sheet at a time.
    func explain(_ scope: AmountScope) {
        guard sheet != .report, sheet != .welcome else { return }
        sheet = .origin(scope)
    }

    /// The main amount of the page on screen (menu bar, without the mouse):
    /// the open project or agent when there is one, else the page's total.
    func explainPage() {
        guard !showsNoAgent else { return }
        switch sidebar ?? .vueEnsemble {
        case .vueEnsemble: explain(usage.scope(.days30))
        case .activite: explain(usage.yearScope)
        case .projets: explain(usage.selected.map { usage.scope().with(project: $0.id) } ?? usage.scope())
        case .modeles: explain(usage.scope())
        case .agents: explain(usage.agentScope(usage.selectedAgentLine.flatMap { $0.enabled ? $0.id : nil }))
        }
    }
}

extension UsageModel {
    /// A period up to today (the page's by default), of the filter's agent.
    func scope(_ period: Period? = nil) -> AmountScope { AmountScope(.period(period ?? self.period, today: report.today), agent: agent) }

    /// The period of the Agents page: one agent, or every agent, whatever the filter.
    func agentScope(_ agent: AgentID?) -> AmountScope { AmountScope(.period(period, today: fullReport.today), agent: agent) }

    /// The 24 last hours, from the second the page was counted.
    var dayScope: AmountScope { AmountScope(.last24Hours(since: (loadedAt ?? Store.today).addingTimeInterval(-24 * 3600)), agent: agent) }

    /// The map of Activité.
    var yearScope: AmountScope { AmountScope(.lastDays(HeatmapLayout.windowLength, today: report.today), agent: agent) }

    /// The same amount as the pages show it now: the 24 last hours slide, and
    /// a period ends today, even with the panel open at midnight.
    func current(_ scope: AmountScope) -> AmountScope {
        var scope = scope
        switch scope.span {
        case .last24Hours: scope.span = dayScope.span
        case let .period(period, _): scope.span = .period(period, today: fullReport.today)
        case let .lastDays(count, _): scope.span = .lastDays(count, today: fullReport.today)
        case .day, .week: break
        }
        return scope
    }
}

/// An amount a click explains (P-025). It looks like the text it replaces; the
/// line under it and the hand show on hover. Without a scope it is plain text.
struct Amount: View {
    /// Optional on purpose: a table that drops a column draws its cells a last
    /// time without their environment, and asking for the model there stops the app.
    @Environment(AppModel.self) private var model: AppModel?
    let text: String
    let scope: AmountScope?
    /// Hover help, when there is more to say than « See where this number comes from ».
    var help: String?
    @State private var hovering = false

    init(_ text: String, _ scope: AmountScope?, help: String? = nil) {
        self.text = text
        self.scope = scope
        self.help = help
    }

    var body: some View {
        if let scope {
            Button { model?.explain(scope) } label: {
                Text(text)
                    .underline(hovering)
                    .monospacedDigit()
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .onHover { hovering = $0 }
            .help(help ?? OriginText.help())
            .accessibilityHint(OriginText.help())
        } else {
            Text(text).monospacedDigit()
        }
    }
}

extension View {
    /// A click on a bar of this chart explains it. `scope` gives the amount at
    /// a value of the x axis, nil where there is no bar; `hovered` is the value
    /// under the mouse, for the hand. `spoken` gives the same bars without the
    /// mouse: VoiceOver and Full Keyboard Access list them as the chart's actions.
    func explainsBars<X: Plottable>(hovered: X?, spoken: [SpokenBar], _ scope: @escaping (X) -> AmountScope?) -> some View {
        modifier(SpokenBars(bars: spoken)).modifier(BarExplainer(isOnBar: hovered.flatMap(scope) != nil) { chart, x in chart.value(atX: x, as: X.self).flatMap(scope) })
    }
}

/// A bar as VoiceOver names it, and what it explains.
struct SpokenBar {
    let text: String
    /// nil for a bar of tokens or of responses: read, with nothing to open.
    let scope: AmountScope?
}

struct SpokenBars: ViewModifier {
    @Environment(AppModel.self) private var model
    let bars: [SpokenBar]

    func body(content: Content) -> some View {
        content
            // Left to itself, a chart groups its bars by spans of days and reads the dates without the amounts.
            .accessibilityChildren {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                    if let scope = bar.scope {
                        Button(bar.text) { model.explain(scope) }
                    } else {
                        Text(bar.text)
                    }
                }
            }
            .accessibilityActions {
                ForEach(bars.filter { $0.scope != nil }, id: \.scope) { bar in
                    Button(bar.text) { if let scope = bar.scope { model.explain(scope) } }
                }
            }
    }
}

/// The bar comes from the place of the click, not from the chart's own hover:
/// a click right after a scroll, without a move of the mouse, finds its bar too.
private struct BarExplainer: ViewModifier {
    @Environment(AppModel.self) private var model
    let isOnBar: Bool
    /// The amount at a place on the x axis, counted from the left of the plot.
    let scope: (ChartProxy, CGFloat) -> AmountScope?
    @State private var plot = Plot()

    /// Where the chart drew its bars, written at each layout. Not observed: only a click reads it.
    private final class Plot {
        var chart: ChartProxy?
        var frame = CGRect.zero
    }

    func body(content: Content) -> some View {
        content
            .chartBackground { chart in
                GeometryReader { geometry in
                    let _ = plot.chart = chart
                    let _ = plot.frame = chart.plotFrame.map { geometry[$0] } ?? .zero
                    Color.clear
                }
            }
            .contentShape(.rect)
            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                guard let chart = plot.chart, plot.frame.contains(tap.location),
                      let scope = scope(chart, tap.location.x - plot.frame.minX) else { return }
                model.explain(scope)
            })
            .pointerStyle(isOnBar ? .link : nil)
    }
}

/// View > « D'où vient ce chiffre ? »
struct OriginCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button(OriginText.title()) {
                openWindow(id: "main")
                model.explainPage()
            }
            .keyboardShortcut("i", modifiers: .command)
        }
    }
}
