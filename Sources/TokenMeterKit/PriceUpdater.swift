import Foundation

/// Why a table was refused (P-014): the old one stays.
public enum PriceRefusalReason: Sendable, Equatable, Codable {
    /// Not a table at all, or no model of ours in it.
    case unreadable
    /// Anthropic or OpenAI has no model in it.
    case missingProvider(String)
    /// A negative price, or not a number.
    case invalidPrice(model: String)
    /// Far fewer models than last time from this source.
    case tooFewModels(count: Int, before: Int)
    /// A price multiplied or divided by more than ten.
    case priceJump(model: String, factor: Double)
}

public struct PriceRefusal: Sendable, Equatable, Codable {
    public var date: Date
    public var source: String
    public var reason: PriceRefusalReason
}

/// What a refresh did.
public enum PriceRefresh: Sendable, Equatable {
    /// Taken from `source`: models with a new price from today, and models that had none and now have one.
    case updated(source: String, changed: [String], added: [String])
    /// Taken from `source`, nothing new.
    case unchanged(source: String)
    /// Every source answered, but with an abnormal table: the old one stays.
    case refused([PriceRefusal])
    /// No source answered (no connection, a site down): the old table stays.
    case failed
    /// The person turned the connection off.
    case disabled
}

/// What `PriceUpdater` keeps between launches, next to the database: the
/// table with every dated price, and what happened to the refreshes.
struct PriceFile: Codable {
    var format = 1
    var models: [String: ModelPrices]
    var date: Date
    var source: String
    /// The `BundledPrices.built` this file has taken in.
    var bundleBuilt: String
    var lastAttempt: Date?
    var lastSuccess: Date?
    var lastRefusal: PriceRefusal?
}

extension PriceTable {
    /// Takes in what a source says today (P-014):
    /// - a model with no price gets this one for every day, past ones too
    ///   (otherwise its first responses would stay « Prix inconnu » forever);
    /// - a model whose price this source gives differently from last time
    ///   gets the new price from `day` on: the days before keep theirs;
    /// - a source seen for the first time on a model only notes what it says:
    ///   two sources that round differently never make a price change;
    /// - a model the source no longer lists keeps its prices.
    /// Returns the ids that changed and those that were added.
    @discardableResult
    mutating func merge(_ snapshot: [String: SourceModel], source: String, day: Date) -> (changed: [String], added: [String]) {
        var changed: [String] = [], added: [String] = []
        for (id, model) in snapshot.sorted(by: { $0.key < $1.key }) {
            let bare = PriceRules.undated(id)
            var fromBase = false
            if models[id] == nil, bare != id, var base = models[bare] {
                // A dated id (`gpt-4o-2024-05-13`) new to the table, whose undated
                // model has prices: it starts from that model's history, so its
                // past days keep the price they were counted at.
                base.seen = [:]
                base.released = base.released ?? model.released
                models[id] = base
                fromBase = true
            }
            guard var entry = models[id] else {
                models[id] = ModelPrices(provider: model.provider, released: model.released,
                                         points: [PricePoint(since: nil, pricing: model.pricing, origin: source, checked: nil)],
                                         seen: [source: model.pricing])
                added.append(id)
                continue
            }
            if entry.released == nil { entry.released = model.released }
            // The table of a new version of the app is checked at the source: it
            // counts from `day` even where it speaks of a model for the first time.
            let moved = entry.seen[source].map { !$0.same(as: model.pricing) } ?? (source == "bundled" || fromBase)
            if moved, let current = entry.point(at: day), !current.pricing.same(as: model.pricing) {
                let point = PricePoint(since: day, pricing: model.pricing, origin: source, checked: nil)
                entry.points.removeAll { ($0.since ?? .distantPast) >= day && $0.since != nil }
                entry.points.append(point)
                changed.append(id)
            }
            entry.seen[source] = model.pricing
            models[id] = entry
        }
        return (changed.sorted(), added.sorted())
    }

    /// Why a table from `source` should not be taken, nil when it looks right.
    func refusal(of snapshot: [String: SourceModel], source: String, at date: Date) -> PriceRefusalReason? {
        guard !snapshot.isEmpty else { return .unreadable }
        for provider in ["anthropic", "openai"] where !snapshot.values.contains(where: { $0.provider == provider }) {
            return .missingProvider(provider)
        }
        for (id, model) in snapshot.sorted(by: { $0.key < $1.key }) {
            let prices = [model.pricing.price] + (model.pricing.long.map { [$0] } ?? [])
            if prices.flatMap(\.all).contains(where: { !$0.isFinite || $0 < 0 }) { return .invalidPrice(model: id) }
        }
        let before = models.values.filter { $0.seen[source] != nil }.count
        if before >= 20, snapshot.count * 2 < before { return .tooFewModels(count: snapshot.count, before: before) }
        for (id, model) in snapshot.sorted(by: { $0.key < $1.key }) {
            guard let current = models[id]?.point(at: date)?.pricing else { continue }
            // Every price: input, cache writes and reads, output, and the long
            // tier (a new long tier against the standard price).
            var pairs = Array(zip(current.price.all, model.pricing.price.all))
            if let long = model.pricing.long { pairs += Array(zip((current.long ?? current.price).all, long.all)) }
            for (old, new) in pairs where old > 0 {
                let factor = new / old
                if factor > 10 || factor < 0.1 { return .priceJump(model: id, factor: factor) }
            }
        }
        return nil
    }
}

/// Keeps the price table up to date (P-014): the bundled one without a
/// connection, else the newest from models.dev, or from LiteLLM when
/// models.dev does not answer or sends an abnormal table. Once a day, and
/// never when the person turned it off. Every request is a plain download of
/// a public file: no cookie, no identifier, no parameter, a generic name.
/// Hand corrections are kept here too, and come before every table.
///
/// Files, in `folder` (next to the database): `prices.json` (every dated
/// price, and how the refreshes went), `corrections.json`.
public actor PriceUpdater {
    /// `UserDefaults` key of the switch (default on). Ticket 07 shows it in Settings.
    public static let enabledKey = "prices.autoUpdate"
    /// A refresh is due a day after the last good one, and an hour after any try.
    public static let interval: TimeInterval = 24 * 3600
    public static let retry: TimeInterval = 3600
    /// The biggest download taken (models.dev is about 8 MB, LiteLLM 7 MB).
    static let maxBytes = 64 << 20

    public typealias Fetch = @Sendable (URL) async throws -> Data

    let folder: URL
    private let fetch: Fetch
    private let now: @Sendable () -> Date
    private let timeZone: TimeZone
    private let isEnabled: @Sendable () -> Bool
    private var file: PriceFile?
    private var corrections: [String: PriceCorrection] = [:]
    private let bundled: PriceTable

    public init(folder: URL, fetch: @escaping Fetch = PriceUpdater.download, now: @escaping @Sendable () -> Date = { Date() },
                timeZone: TimeZone = .autoupdatingCurrent, isEnabled: @escaping @Sendable () -> Bool) {
        self.folder = folder
        self.fetch = fetch
        self.now = now
        self.timeZone = timeZone
        self.isEnabled = isEnabled
        bundled = .standard
    }

    /// Tests: another bundled table.
    init(folder: URL, bundled: PriceTable, bundleBuilt: String, fetch: @escaping Fetch, now: @escaping @Sendable () -> Date,
         timeZone: TimeZone, isEnabled: @escaping @Sendable () -> Bool) {
        self.folder = folder
        self.fetch = fetch
        self.now = now
        self.timeZone = timeZone
        self.isEnabled = isEnabled
        self.bundled = bundled
        self.bundleBuiltOverride = bundleBuilt
    }
    private var bundleBuiltOverride: String?
    private var bundleBuilt: String { bundleBuiltOverride ?? BundledPrices.built }

    var pricesURL: URL { folder.appending(path: "prices.json") }
    var correctionsURL: URL { folder.appending(path: "corrections.json") }

    /// The table to use now: the one kept from the last refreshes (with
    /// what a newer bundled table brings), else the bundled one; corrections on top.
    public func table() -> PriceTable {
        let file = loaded()
        var table = bundled
        table.models = file.models
        table.date = file.date
        table.source = file.source
        table.corrections = corrections
        return table
    }

    /// The day refreshes count from: midnight of today in the Mac's time zone.
    private func today() -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.startOfDay(for: now())
    }

    private func loaded() -> PriceFile {
        if let file { return file }
        corrections = (try? Data(contentsOf: correctionsURL)).flatMap { try? JSONDecoder.prices.decode([String: PriceCorrection].self, from: $0) } ?? [:]
        var file: PriceFile
        if let data = try? Data(contentsOf: pricesURL) {
            if let decoded = try? JSONDecoder.prices.decode(PriceFile.self, from: data) {
                file = decoded
            } else {
                // Unreadable: kept aside, and the bundled table starts again.
                try? FileManager.default.removeItem(at: URL(fileURLWithPath: pricesURL.path + ".damaged"))
                try? FileManager.default.moveItem(at: pricesURL, to: URL(fileURLWithPath: pricesURL.path + ".damaged"))
                file = PriceFile(models: bundled.models, date: bundled.date, source: bundled.source, bundleBuilt: bundleBuilt)
            }
        } else {
            file = PriceFile(models: bundled.models, date: bundled.date, source: bundled.source, bundleBuilt: bundleBuilt)
        }
        if file.bundleBuilt < bundleBuilt { takeInNewerBundle(&file) }
        self.file = file
        save()
        return file
    }

    /// A new version of the app brings a newer table: its prices count from
    /// today, like a refresh (new models for every day). The raw sources it
    /// was made from are taken only when they are newer than the last refresh.
    private func takeInNewerBundle(_ file: inout PriceFile) {
        var table = PriceTable(models: file.models)
        let day = today()
        let built = PriceSources.day(bundleBuilt)
        if (file.lastSuccess ?? .distantPast) < built {
            for source in ["litellm", "models.dev"] {
                let snapshot = bundled.models.compactMapValues { entry -> SourceModel? in
                    entry.seen[source].map { SourceModel(provider: entry.provider, released: entry.released, pricing: $0) }
                }
                table.merge(snapshot, source: source, day: day)
            }
        }
        let official = bundled.models.compactMapValues { entry -> SourceModel? in
            entry.seen["bundled"].map { SourceModel(provider: entry.provider, released: entry.released, pricing: $0) }
        }
        table.merge(official, source: "bundled", day: day)
        file.models = table.models
        file.bundleBuilt = bundleBuilt
        if file.date < bundled.date { file.date = bundled.date; file.source = bundled.source }
    }

    private func save() {
        guard let file else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder.prices.encode(file) { try? data.write(to: pricesURL, options: .atomic) }
    }

    // MARK: Refreshing

    /// When the last refresh tried, when one last worked, and the last refusal.
    public func status() -> (lastAttempt: Date?, lastSuccess: Date?, lastRefusal: PriceRefusal?) {
        let file = loaded()
        return (file.lastAttempt, file.lastSuccess, file.lastRefusal)
    }

    /// True when a refresh should run now: a day after the last good one,
    /// an hour after the last try.
    public func isDue() -> Bool {
        let file = loaded(), date = now()
        if let success = file.lastSuccess, date.timeIntervalSince(success) < Self.interval { return false }
        if let attempt = file.lastAttempt, date.timeIntervalSince(attempt) < Self.retry { return false }
        return true
    }

    /// Refreshes when it is due and allowed; nil when nothing was tried.
    public func refreshIfDue() async -> PriceRefresh? {
        guard isEnabled() else { return nil }
        guard isDue() else { return nil }
        return await refresh()
    }

    /// Downloads models.dev, else LiteLLM, checks the table and takes it in.
    public func refresh() async -> PriceRefresh {
        guard isEnabled() else { return .disabled }
        _ = loaded()
        file!.lastAttempt = now()
        save()
        var refusals: [PriceRefusal] = []
        let sources: [(String, URL, (Data) throws -> [String: SourceModel])] = [
            ("models.dev", PriceSources.modelsDevURL, PriceSources.modelsDev),
            ("litellm", PriceSources.liteLLMURL, PriceSources.liteLLM),
        ]
        for (source, url, parse) in sources {
            let snapshot: [String: SourceModel]
            do {
                let data = try await fetch(url)
                guard data.count <= Self.maxBytes else { throw PriceSourceError(reason: "too big") }
                snapshot = try parse(data)
            } catch {
                continue
            }
            var table = PriceTable(models: file!.models)
            if let reason = table.refusal(of: snapshot, source: source, at: now()) {
                refusals.append(PriceRefusal(date: now(), source: source, reason: reason))
                continue
            }
            let (changed, added) = table.merge(snapshot, source: source, day: today())
            file!.models = table.models
            file!.lastSuccess = now()
            file!.date = now()
            file!.source = source
            save()
            return changed.isEmpty && added.isEmpty ? .unchanged(source: source) : .updated(source: source, changed: changed, added: added)
        }
        if let last = refusals.last { file!.lastRefusal = last }
        save()
        return refusals.isEmpty ? .failed : .refused(refusals)
    }

    /// The real download: an ephemeral session, no cookie, no cache, no
    /// identifier, a generic program name. Only the status 200 is taken.
    /// The only headers set by Token Meter on a price request.
    static let headers = ["User-Agent": "TokenMeter", "Accept-Language": "en", "Accept": "application/json"]

    public static let download: Fetch = { url in
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 60
        // Fixed values, the same on every Mac: without them, the system would
        // add the person's languages (Accept-Language: fr-FR…).
        configuration.httpAdditionalHeaders = PriceUpdater.headers
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        for (name, value) in PriceUpdater.headers { request.setValue(value, forHTTPHeaderField: name) }
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw PriceSourceError(reason: "HTTP status") }
        return data
    }

    // MARK: Corrections (P-014; the screen comes with ticket 07)

    /// Sets a price by hand: it comes before every table, for every day.
    public func setCorrection(_ pricing: Pricing, for model: String) throws {
        _ = loaded()
        corrections[model] = PriceCorrection(pricing: pricing, made: now())
        try saveCorrections()
    }

    /// Back to the table's price.
    public func removeCorrection(for model: String) throws {
        _ = loaded()
        corrections[model] = nil
        try saveCorrections()
    }

    /// The files this updater keeps (« Tout effacer » deletes them).
    public nonisolated var files: [URL] {
        [folder.appending(path: "prices.json"), folder.appending(path: "corrections.json"),
         folder.appending(path: "prices.json.damaged")]
    }

    /// « Tout effacer »: deletes the files and forgets what was read from
    /// them, so nothing is written back. The bundled table comes again.
    public func forget() {
        for url in files { try? FileManager.default.removeItem(at: url) }
        if (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true {
            try? FileManager.default.removeItem(at: folder)
        }
        file = nil
        corrections = [:]
    }

    private func saveCorrections() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder.prices.encode(corrections).write(to: correctionsURL, options: .atomic)
    }
}

extension JSONEncoder {
    static var prices: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

extension JSONDecoder {
    static var prices: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
