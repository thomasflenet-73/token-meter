import TokenMeterKit
import SwiftUI

/// The sheet on the main window: one at a time.
enum MainSheet: Identifiable, Hashable {
    /// Help > Report a Problem (P-035).
    case report
    /// « D'où vient ce chiffre ? » (P-025).
    case origin(AmountScope)

    var id: Self { self }
}

extension AppModel {
    /// Opens the panel that explains an amount. Nothing happens over the
    /// problem report: one sheet at a time.
    func explain(_ scope: AmountScope) {
        guard sheet != .report else { return }
        sheet = .origin(scope)
    }

    /// The main amount of the page on screen (menu bar, without the mouse):
    /// the open project or agent when there is one, else the page's total.
    func explainPage() {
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
    @Environment(AppModel.self) private var model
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
            Button { model.explain(scope) } label: {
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
    /// A click on the bar under the mouse explains it; `scope` is nil when there is none, or nothing in it.
    func explainsBar(_ scope: AmountScope?) -> some View { modifier(BarExplainer(scope: scope)) }
}

private struct BarExplainer: ViewModifier {
    @Environment(AppModel.self) private var model
    let scope: AmountScope?

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .simultaneousGesture(TapGesture().onEnded { if let scope { model.explain(scope) } })
            .pointerStyle(scope == nil ? nil : .link)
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
