import AppKit
import TokenMeterKit

/// What Réglages > Agents, Prix and Données do (ticket 07, P-026). Each
/// action goes through the engine, then the pages load again.
extension AppModel {
    // MARK: Agents

    /// Claude Code and Codex, always, then any other agent the database knows.
    func loadAgents() async {
        guard let found = try? await engine.agents() else { return }
        let order: [AgentID] = [.claudeCode, .codex]
        agents = found.sorted { (order.firstIndex(of: $0.info.id) ?? 99, $0.info.id) < (order.firstIndex(of: $1.info.id) ?? 99, $1.info.id) }
    }

    /// What Réglages > Agents shows when it opens: the agents, then the folders found.
    func loadAgentsTab() async {
        await loadAgents()
        await lookForAgents()
        let ids = agents.map(\.info.id)
        agentFoldersFound = await Task.detached { Dictionary(uniqueKeysWithValues: ids.map { ($0, Store.foundFolders($0)) }) }.value
    }

    /// Cuts an agent or brings it back (glossary: « Couper », « Remettre »).
    func setAgent(_ id: AgentID, enabled: Bool) async {
        try? await engine.setAgent(id, enabled: enabled)
        await loadAgents()
    }

    /// Reads an agent in the folder the person chose (nil: back to the
    /// folders found). The history stays; the engine starts again on the new folders.
    func chooseFolder(_ id: AgentID, _ folder: URL?) async {
        Store.setChosenFolder(id, folder)
        activity.restart()
        await activity.waitForRead()
        await loadAgents()
    }

    // MARK: Prices

    /// Sets a model's price by hand, for every day, and every page follows.
    func setCorrection(_ pricing: Pricing, for model: String) async throws {
        guard let prices else { return }
        try await prices.setCorrection(pricing, for: model)
        await engine.setPrices(await prices.table())
        await usage.refreshNow()
    }

    /// Back to the table's price.
    func removeCorrection(for model: String) async throws {
        guard let prices else { return }
        try await prices.removeCorrection(for: model)
        await engine.setPrices(await prices.table())
        await usage.refreshNow()
    }

    /// « Mettre à jour maintenant ».
    func refreshPrices() async -> PriceRefresh? {
        guard let prices else { return nil }
        let result = await prices.refresh()
        if case .updated = result { await engine.setPrices(await prices.table()) }
        return result
    }

    // MARK: Data

    func backUpNow() async throws -> URL? {
        try await noting(.backingUp) { try await engine.backUpNow() }
    }

    /// Puts a backup in place; the database of the moment is kept first.
    func restore(_ backup: URL) async throws {
        usage.selectedProject = nil
        activity.closeDetail()
        do {
            try await engine.restore(from: backup)
        } catch {
            // Nothing was replaced, but the engine stopped: it watches again.
            note(Problem(error, doing: .restoring))
            activity.restart()
            throw error
        }
        activity.restart()
        await activity.waitForRead()
        await usage.refreshNow()
        loadRepairNotice()
    }

    func erasePreview() async throws -> ErasePreview {
        try await engine.erasePreview()
    }

    /// « Tout effacer »: the database, its backups, the repair files and the
    /// price corrections. The agents cut stay cut (the engine keeps them
    /// beside the database). Then the logs left on the Mac are read like at
    /// a first launch.
    func eraseEverything() async throws {
        usage.selectedProject = nil
        activity.closeDetail()
        do {
            try await engine.eraseEverything(alsoFiles: prices?.files ?? [])
        } catch {
            // The engine stopped: it reads and watches again with what is left.
            note(Problem(error, doing: .erasing))
            activity.restart()
            throw error
        }
        if let prices {
            await prices.forget()
            await engine.setPrices(await prices.table())
        } else {
            await engine.setPrices(.standard)
        }
        repairNotice = nil
        Self.problems = []
        activity.restart()
        await loadAgents()
    }

    func importCompteur(from source: URL) async throws -> CompteurImportResult {
        try await noting(.importing) { try await engine.importCompteur(from: source) }
    }

    /// The database's place and size, `-wal` included.
    var databaseSize: Int64 {
        let fm = FileManager.default
        return ["", "-wal"].reduce(Int64(0)) { sum, suffix in
            sum + ((try? fm.attributesOfItem(atPath: Store.url.path + suffix)[.size] as? Int64) ?? 0)
        }
    }
}

/// View > Mode discret lives in the app's commands, which do not follow an
/// `@Observable`: the menu watches this mirror, like `MeasureMenuState`.
@MainActor
final class DiscreetMenuState: ObservableObject {
    static let shared = DiscreetMenuState()
    @Published private(set) var on = false
    func update(_ on: Bool) { if self.on != on { self.on = on } }
}

/// A path as people read it: the home folder written `~`.
enum PathText {
    static func short(_ path: String, home: String = NSHomeDirectory()) -> String {
        guard path == home || path.hasPrefix(home + "/") else { return path }
        return "~" + path.dropFirst(home.count)
    }
}
