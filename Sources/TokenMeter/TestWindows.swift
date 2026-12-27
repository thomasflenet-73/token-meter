import AppKit
import ObjectiveC

/// Test and snapshot runs (APP_STORE set) happen while someone works on this
/// Mac: their windows must never show in front of that person's own.
///
/// Every window of such a run is fully transparent, lets the clicks through,
/// and opens behind the windows of the other apps. The pages are laid out and
/// drawn as usual, so the checks and the pictures drawn by the app itself
/// (`cacheDisplay`) do not change.
///
///   APP_SHOW_WINDOWS=1    shows them, to look at a run on purpose. Pictures taken
///                         by `screencapture` need it too: it cannot see a
///                         transparent window.
enum TestWindows {
    static var hidden: Bool {
        Store.isOverridden && (ProcessInfo.processInfo.environment["APP_SHOW_WINDOWS"] ?? "").isEmpty
    }

    /// Called before SwiftUI makes its first window.
    static func hideIfNeeded() {
        guard hidden else { return }
        exchange("orderWindow:relativeTo:", #selector(NSWindow.testRun_order(_:relativeTo:)))
        exchange("setAlphaValue:", #selector(NSWindow.testRun_setAlpha(_:)))
        exchange("setIgnoresMouseEvents:", #selector(NSWindow.testRun_setIgnoresMouse(_:)))
        exchange("makeKeyAndOrderFront:", #selector(NSWindow.testRun_makeKeyAndOrderFront(_:)))
        exchange("orderFront:", #selector(NSWindow.testRun_orderFront(_:)))
        exchange("orderFrontRegardless", #selector(NSWindow.testRun_orderFrontRegardless))
    }

    private static func exchange(_ original: String, _ replacement: Selector) {
        guard let old = class_getInstanceMethod(NSWindow.self, NSSelectorFromString(original)),
              let new = class_getInstanceMethod(NSWindow.self, replacement) else {
            fatalError("a test run cannot hide its windows: NSWindow has no \(original)")
        }
        method_exchangeImplementations(old, new)
    }
}

/// The implementations are exchanged: inside each one, the call to itself is AppKit's own method.
extension NSWindow {
    private func testRun_vanish() {
        testRun_setAlpha(0)
        testRun_setIgnoresMouse(true)
    }

    @objc fileprivate func testRun_order(_ place: NSWindow.OrderingMode, relativeTo other: Int) {
        guard place != .out else { return testRun_order(place, relativeTo: other) }
        testRun_vanish()
        testRun_order(.below, relativeTo: 0)
    }

    @objc fileprivate func testRun_setAlpha(_ value: CGFloat) {
        testRun_setAlpha(0)
    }

    /// An invisible window in front of someone's own must never take their clicks.
    @objc fileprivate func testRun_setIgnoresMouse(_ value: Bool) {
        testRun_setIgnoresMouse(true)
    }

    @objc fileprivate func testRun_makeKeyAndOrderFront(_ sender: Any?) {
        testRun_vanish()
        testRun_makeKeyAndOrderFront(sender)
    }

    @objc fileprivate func testRun_orderFront(_ sender: Any?) {
        testRun_vanish()
        testRun_orderFront(sender)
    }

    @objc fileprivate func testRun_orderFrontRegardless() {
        testRun_vanish()
        testRun_orderFrontRegardless()
    }
}
