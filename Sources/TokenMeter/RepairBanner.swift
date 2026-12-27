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
