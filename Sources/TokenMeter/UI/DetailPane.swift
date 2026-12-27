import SwiftUI

/// A list and the detail of its chosen row, drawn by the app (ticket 03b).
///
/// Why not SwiftUI's `.inspector`: in a narrow window, its split view child
/// recomputed its minimum width in the middle of a layout pass and asked for
/// another pass, again and again, until AppKit stopped the app ("more Update
/// Constraints in Window passes than there are views in the window"; in the
/// crash stack, `SplitViewChildController.hostingView(_:didUpdateMinSize:)`).
/// It also depended on the moment, so no delay could hide it for sure.
///
/// This pane holds no split view. It reads the width it is given and shows
///   - beside: the list on the left, the detail in a panel of fixed width on
///     the right, with a close button (Escape);
///   - instead: when the list would have less than `listMinimum` next to the
///     panel, the detail takes the list's place, under a back button (Escape).
/// Its minimum width is zero whatever is chosen, so the window's columns never
/// resize because of it. The list is told the width it gets, to drop the
/// columns that would not fit. The Projets page uses it; the Agents page
/// (ticket 08) is meant to use it as it is.
struct DetailPane<Main: View, Detail: View>: View {
    /// The detail is open (a row is chosen).
    let isPresented: Bool
    /// The narrowest list worth keeping beside the panel.
    var listMinimum: CGFloat = 400
    /// The back button's title when the detail takes the list's place: "All Projects".
    let backTitle: String
    /// What the close and back buttons say on hover.
    let closeHelp: String
    /// Closes the detail (clears the chosen row).
    let close: () -> Void
    /// The list, given the width it gets.
    @ViewBuilder let main: (CGFloat) -> Main
    @ViewBuilder let detail: () -> Detail

    /// The panel's width beside the list. Fixed: a width that followed the
    /// window would make the layout depend on itself again.
    static var panelWidth: CGFloat { 320 }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let beside = width >= Self.panelWidth + 1 + listMinimum
            Group {
                if isPresented && !beside {
                    instead
                } else {
                    HStack(spacing: 0) {
                        main(isPresented ? width - Self.panelWidth - 1 : width)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if isPresented {
                            Divider()
                            panel
                        }
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    /// The detail beside the list, its close button at the top.
    private var panel: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(String(localized: "Close", comment: "Closes a detail panel"), systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .keyboardShortcut(.cancelAction)
                    .help(closeHelp)
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.md)
            detail()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: Self.panelWidth)
        .frame(maxHeight: .infinity)
        .modifier(DetailPaneProbe.Measure(beside: true))
    }

    /// The detail in the list's place, under a back button.
    private var instead: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: close) {
                Label(backTitle, systemImage: "chevron.backward")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(.cancelAction)
            .help(closeHelp)
            .padding(.horizontal, Space.margin)
            .padding(.vertical, Space.md)
            Divider()
            detail()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .modifier(DetailPaneProbe.Measure(beside: false))
    }
}

/// What the self-test reads to know the detail is on screen: its frame in
/// the window and whether it sits beside the list. Written on every layout of
/// the detail, cleared when it goes away.
@MainActor
enum DetailPaneProbe {
    static var frame: CGRect = .zero
    static var beside = false

    struct Measure: ViewModifier {
        let beside: Bool
        func body(content: Content) -> some View {
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    DetailPaneProbe.frame = frame
                    DetailPaneProbe.beside = beside
                }
                .onDisappear { if DetailPaneProbe.beside == beside { DetailPaneProbe.frame = .zero } }
        }
    }
}
