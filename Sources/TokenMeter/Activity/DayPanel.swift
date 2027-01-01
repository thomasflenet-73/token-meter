import TokenMeterKit
import SwiftUI

/// The detail of the clicked day, under the map (S-019): its totals, its
/// hours of activity, its projects and its models with their cost. Escape,
/// the close button or a click on the same case closes it.
struct DayPanel: View {
    @Environment(AppModel.self) private var model
    let detail: DayDetail

    var body: some View {
        Card(title) {
            Button("Close", systemImage: "xmark") { model.activity.closeDetail() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .keyboardShortcut(.cancelAction)
                .help("Close the day’s detail (Escape)")
        } content: {
            if detail.isEmpty {
                Text("No responses that day.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: 0) {
                        Amount(HabitText.dayCost(detail), scope)
                        Text(Formats.separator + UsageText.detail(detail.totals)).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                    if let hours = HabitText.activeHours(detail) {
                        Text(hours)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Space.section) { lists }
                    VStack(alignment: .leading, spacing: Space.lg) { lists }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Detail of \(Formats.longDate(detail.day))")
    }

    /// The amounts of the day, of the filter's agent.
    private var scope: AmountScope { AmountScope(.day(detail.day), agent: model.usage.agent) }

    /// « Mardi 3 novembre 2026 », "Tuesday, November 3, 2026"
    private var title: String { Formats.capitalized(Formats.longDate(detail.day)) }

    @ViewBuilder private var lists: some View {
        list(String(localized: "Projects", comment: "A list in the day’s detail")) {
            ForEach(detail.projects) { project in
                line {
                    ProjectName(project: project)
                } cost: {
                    Amount(AgentText.cost(project.totals), scope.with(project: project.id))
                }
            }
        }
        list(String(localized: "Models", comment: "A list in the day’s detail")) {
            ForEach(detail.models) { item in
                line {
                    HStack(spacing: Space.sm) {
                        ModelSwatch(color: model.usage.color(of: item.id))
                        Text(item.name).lineLimit(1)
                    }
                    .help(item.id)
                } cost: {
                    Amount(UsageText.cost(item), scope.with(model: item.id))
                        .foregroundStyle(item.hasPrice ? .primary : .secondary)
                }
            }
        }
    }

    private func list<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            rows()
        }
        .frame(minWidth: 220, maxWidth: 360, alignment: .leading)
    }

    private func line<Name: View, Cost: View>(@ViewBuilder name: () -> Name, @ViewBuilder cost: () -> Cost) -> some View {
        HStack(spacing: Space.md) {
            name()
            Spacer(minLength: Space.md)
            cost().monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}
