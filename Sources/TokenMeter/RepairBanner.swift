import AppKit
import TokenMeterKit
import SwiftUI

/// Says, above every page, that the database was damaged and replaced
/// (P-015). It is information with nothing to decide, so it sits in the
/// window, not in an alert, and stays until the person closes it, also
/// across launches.
struct RepairBanner: View {
    let notice: RepairNotice
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.md) {
            Label(notice.message(), systemImage: "externaldrive.badge.checkmark")
                .lineLimit(nil)
                .frame(maxWidth: .infinity, alignment: .leading)
            // No Return key: the banner is on every page, and Return belongs to them.
            Button("OK", action: dismiss)
        }
        .font(.callout)
        .padding(Space.md)
        .background(.background.secondary, in: .rect(cornerRadius: Space.sm))
        .overlay(RoundedRectangle(cornerRadius: Space.sm).strokeBorder(.separator))
        // The page below keeps its own top margin: the gap above and below is the same.
        .padding(.horizontal, Space.margin)
        .padding(.top, Space.margin)
        .accessibilityElement(children: .contain)
    }
}

/// « Tout effacer » cut short, and a file Token Meter cannot delete: each
/// launch tries again, and this says which file stops it, until it is gone.
struct EraseBanner: View {
    let file: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.md) {
            Label(EraseBanner.message(file), systemImage: "exclamationmark.triangle")
                .lineLimit(nil)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file)])
            }
        }
        .font(.callout)
        .padding(Space.md)
        .background(.background.secondary, in: .rect(cornerRadius: Space.sm))
        .overlay(RoundedRectangle(cornerRadius: Space.sm).strokeBorder(.separator))
        .padding(.horizontal, Space.margin)
        .padding(.top, Space.margin)
        .accessibilityElement(children: .contain)
    }

    static func message(_ file: String) -> String {
        let name = (file as NSString).lastPathComponent
        return String(localized: "Token Meter could not finish erasing its data: “\(name)” cannot be deleted. It tries again at each launch. Delete this file in the Finder, then open Token Meter again.",
                      comment: "Banner after an erase cut short; the hole is a file name")
    }
}

/// Says, above every page, that an agent changed the format of its logs and
/// that its figures are probably too low since a day (P-017, ticket 09): one
/// sentence per agent, whatever the filter. Nothing to decide, so it sits in
/// the window, not in an alert; it has no button to close it: it goes by
/// itself when the lines are read again and understood (a new version of
/// Token Meter), or when the agent is cut. « Show Details » opens the
/// agent's detail on the Agents page (the Agents page itself for several).
struct FormatBanner: View {
    let alerts: [FormatAlert]
    let today: DayKey
    let showDetails: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.md) {
            Label {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(alerts) { alert in
                        Text(alert.message(today: today))
                            .lineLimit(nil)
                    }
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(alerts.count == 1 ? String(localized: "Show Details", comment: "Button of the banner of a change of format: opens the agent's detail")
                                     : String(localized: "Show Agents", comment: "Button of the banner of a change of format for several agents: opens the Agents page"),
                   action: showDetails)
                .help(String(localized: "See how many lines Token Meter could not read, on the Agents page",
                             comment: "Hover help of the banner's button"))
        }
        .font(.callout)
        .padding(Space.md)
        .background(.background.secondary, in: .rect(cornerRadius: Space.sm))
        .overlay(RoundedRectangle(cornerRadius: Space.sm).strokeBorder(.separator))
        .padding(.horizontal, Space.margin)
        .padding(.top, Space.margin)
        .accessibilityElement(children: .contain)
    }
}
