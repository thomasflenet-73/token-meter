import TokenMeterKit
import Foundation
import WidgetKit

/// Feeds the desktop widget (S-027): after every load of Vue d'ensemble, writes
/// the widget's file (`WidgetSnapshot`) and asks WidgetKit to draw it again.
///
/// macOS limits how often an app in the background may reload a widget (a few
/// dozen times a day). So the file is written at every load, but WidgetKit is
/// asked at most once every `reloadInterval`, and only when a figure changed;
/// a change inside that interval waits for its end. The widget also reads the
/// file by itself every 15 minutes. Test runs (APP_STORE) write next to their
/// store and never touch the real widget.
final class WidgetFeed {
    static let reloadInterval: TimeInterval = 10 * 60

    /// Where the file goes: the App Group container, or the test store's folder.
    let file: URL?
    private(set) var written: WidgetSnapshot?
    private(set) var lastReload: Date?
    private(set) var reloads = 0
    private var pending: Task<Void, Never>?
    private let reloadsWidget: Bool

    init(file: URL?, reloadsWidget: Bool) {
        self.file = file
        self.reloadsWidget = reloadsWidget
    }

    static func forStore() -> WidgetFeed {
        if Store.isOverridden {
            return WidgetFeed(file: Store.url.deletingLastPathComponent().appending(path: "TokenMeter-widget.json"),
                              reloadsWidget: false)
        }
        return WidgetFeed(file: WidgetSnapshot.sharedFile, reloadsWidget: true)
    }

    func publish(_ snapshot: WidgetSnapshot, now: Date = .now) {
        guard let file else { return }
        let changed = !snapshot.sameFigures(as: written)
        do { try snapshot.write(to: file) } catch { return }
        written = snapshot
        guard changed else { return }
        let wait = Self.delay(lastReload: lastReload, now: now)
        if wait <= 0 {
            reload(now: now)
        } else if pending == nil {
            pending = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                self?.pending = nil
                self?.reload(now: .now)
            }
        }
    }

    /// Seconds before the next reload may happen: 0 when it may happen now.
    static func delay(lastReload: Date?, now: Date) -> TimeInterval {
        guard let lastReload else { return 0 }
        return max(0, reloadInterval - now.timeIntervalSince(lastReload))
    }

    private func reload(now: Date) {
        lastReload = now
        reloads += 1
        if reloadsWidget { WidgetCenter.shared.reloadAllTimelines() }
    }
}
