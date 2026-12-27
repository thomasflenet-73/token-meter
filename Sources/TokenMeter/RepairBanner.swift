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
