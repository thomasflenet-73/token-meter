import TokenMeterKit
import SwiftUI

/// The band at the top of the Activité page while the logs are read (S-003).
/// It is information, with nothing to do, so it sits in the page: no sheet,
/// no alert. When it ends it says how many sessions were read, then folds.
struct ReadingBanner: View {
    let activity: ActivityModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            switch activity.banner {
            case .reading(let done, let total):
                Text(HeatmapText.readingTitle(done: done, total: total))
                    .monospacedDigit()
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                    .accessibilityHidden(true)
            case .finished(let sessions):
                Label(HeatmapText.readingDone(sessions: sessions), systemImage: "checkmark.circle")
            case .hidden:
                EmptyView()
            }
            if let message = HeatmapText.unreadable(count: activity.unreadable.count) {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .help(activity.unreadable.map { ($0 as NSString).lastPathComponent }.joined(separator: "\n"))
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.md)
        .background(.quaternary, in: .rect(cornerRadius: Space.sm))
        .overlay(alignment: .topTrailing) {
            // Journals that were skipped keep the banner: it can be closed.
            if case .finished = activity.banner, !activity.unreadable.isEmpty {
                Button("Close", systemImage: "xmark") { activity.dismissBanner() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .padding(Space.sm)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }

    private var label: String {
        if case .finished(let sessions) = activity.banner { return HeatmapText.readingDone(sessions: sessions) }
        return String(localized: "Reading logs", comment: "What VoiceOver says of the banner while the logs are read")
    }

    private var value: String {
        if case .reading(let done, let total) = activity.banner { return HeatmapText.percent(done: done, total: total) }
        return HeatmapText.unreadable(count: activity.unreadable.count) ?? ""
    }
}
