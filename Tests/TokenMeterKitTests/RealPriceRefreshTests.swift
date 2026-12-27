import Foundation
import Testing
@testable import TokenMeterKit

/// A real refresh from models.dev, by hand only: `TOKENMETER_REAL_PRICES=1
/// tools/test.sh --filter RealPriceRefresh`. It goes on the network (one GET
/// of https://models.dev/api.json, nothing about the person in it) and keeps
/// its table in a /tmp folder it then removes.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["TOKENMETER_REAL_PRICES"] == "1"))
struct RealPriceRefreshTests {
    @Test func aRealRefreshFromModelsDev() async throws {
        let folder = URL(fileURLWithPath: "/tmp/TokenMeter-real-prices-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let updater = PriceUpdater(folder: folder, isEnabled: { true })
        let started = Date()
        let result = await updater.refresh()
        let seconds = Date().timeIntervalSince(started)
        let table = await updater.table()
        print("REAL refresh: \(result) in \(String(format: "%.1f", seconds)) s")
        print("REAL table: \(table.models.count) models, source \(table.source), date \(table.date)")
        let status = await updater.status()
        print("REAL status: success \(status.lastSuccess.map { "\($0)" } ?? "none"), refusal \(status.lastRefusal.map { "\($0)" } ?? "none")")
        for id in ["claude-opus-5-6", "claude-sonnet-5-6", "gpt-5.1-codex-mini", "gpt-5.6-luna"] {
            print("REAL \(id): \(table.pricing(for: id).map { "\($0.price)" } ?? "unknown")")
        }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        print("REAL files: \(files.sorted())")
        switch result {
        case .updated, .unchanged: break
        default: Issue.record("\(result)")
        }
    }
}
