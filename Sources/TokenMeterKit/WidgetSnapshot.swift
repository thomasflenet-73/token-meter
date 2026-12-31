import Foundation

/// What the desktop widgets show (S-027): the 13 last weeks of the map in
/// dollars, colored like the Activité page, the 24 last hours, the 7 and 30
/// last days, the projects that cost the most in the 30 last days, as on Vue
/// d'ensemble, and the cost of each of the 14 last days. The app writes it to its own folder after every load
/// (`WidgetFeed`); the widget only reads it. The widget runs in a sandbox and
/// cannot read the logs or the database itself.
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public static let fileName = "widget.json"
    /// Weeks in the large map. The medium one shows the last 12.
    public static let columns = 13
    public static let mediumColumns = 12
    /// Bars of the day by day widget.
    public static let dayCount = 14

    /// When the app wrote it.
    public var updatedAt: Date
    /// The day the map ends on, yyyy-MM-dd in the Mac's time zone.
    public var today: String
    /// Dollars, known prices only, as on Vue d'ensemble.
    public var last24h: Double
    public var last7Days: Double
    public var last30Days: Double
    /// The five projects that cost the most in the 30 last days.
    public var topProjects: [Project]
    /// Column-major, `columns` × 7 (the region's first day of the week first): 0 empty, 1 to 4 the
    /// colors, -1 for a day after today.
    public var levels: [Int]
    /// Dollars of each week of the map, a week per column: the figure above the
    /// map is the sum of the cases it shows.
    public var weeks: [Double]
    /// Dollars of each of the `dayCount` last days, midnight to midnight, today last.
    public var days: [Double]

    public struct Project: Codable, Sendable, Equatable {
        public var name: String
        /// The parent folder, when another project has the same name.
        public var parent: String?
        public var cost: Double

        public init(name: String, parent: String? = nil, cost: Double) {
            self.name = name
            self.parent = parent
            self.cost = cost
        }
    }

    public init(updatedAt: Date, today: String, last24h: Double, last7Days: Double, last30Days: Double,
                topProjects: [Project], levels: [Int], weeks: [Double], days: [Double]) {
        self.updatedAt = updatedAt
        self.today = today
        self.last24h = last24h
        self.last7Days = last7Days
        self.last30Days = last30Days
        self.topProjects = topProjects
        self.levels = levels
        self.weeks = weeks
        self.days = days
    }

    /// The snapshot of these figures. The levels use the year's cut points in
    /// dollars, so a day has the same color as on the Activité page in dollars.
    public static func make(usage: [DayKey: DayUsage], today: DayKey, overview: Overview,
                            now: Date, calendar: Calendar = Lang.current.calendar) -> WidgetSnapshot {
        let year = HeatmapData(layout: HeatmapLayout(today: today, calendar: calendar), usage: usage, measure: .dollars)
        let weeks = HeatmapData(layout: HeatmapLayout(today: today, columns: columns, calendar: calendar),
                                usage: usage, measure: .dollars, scale: year.scale)
        let levels = (0..<(columns * HeatmapLayout.rowCount)).map { index in
            weeks.level(column: index / HeatmapLayout.rowCount, row: index % HeatmapLayout.rowCount) ?? -1
        }
        let top = overview.topProjects.prefix(Overview.topCount).map {
            Project(name: $0.name, parent: $0.parent, cost: $0.cost)
        }
        let costs = (0..<columns).map { column in
            (0..<HeatmapLayout.rowCount).reduce(0) { sum, row in
                sum + (weeks.layout.day(column: column, row: row).flatMap { usage[$0]?.cost } ?? 0)
            }
        }
        let days = (0..<dayCount).reversed().map { usage[today.adding(days: -$0)]?.cost ?? 0 }
        return WidgetSnapshot(updatedAt: now, today: today.description, last24h: overview.last24h.cost,
                              last7Days: overview.last7Days.cost, last30Days: overview.last30Days.cost,
                              topProjects: top, levels: levels, weeks: costs, days: days)
    }

    /// The level of a case of the last `count` weeks (`column` 0 = the oldest
    /// of them), -1 after today or out of range.
    public func level(column: Int, row: Int, of count: Int) -> Int {
        let first = Self.columns - min(max(count, 1), Self.columns)
        let index = (first + column) * HeatmapLayout.rowCount + row
        guard (0..<HeatmapLayout.rowCount).contains(row), column >= 0, levels.indices.contains(index) else { return -1 }
        return levels[index]
    }

    /// Dollars of the last `count` weeks of the map, the current one included.
    public func cost(ofLastWeeks count: Int) -> Double { weeks.suffix(count).reduce(0, +) }

    /// The day the map ends on, nil if the file is damaged.
    public var todayKey: DayKey? {
        let parts = today.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return DayKey(year: parts[0], month: parts[1], day: parts[2])
    }

    /// The same figures, written at another time: what tells two loads apart.
    public func sameFigures(as other: WidgetSnapshot?) -> Bool {
        guard var other else { return false }
        other.updatedAt = updatedAt
        return self == other
    }

    // MARK: The file

    /// `~/Library/Application Support/Token Meter/Widget/widget.json`. A shared
    /// App Group needs a certificate, so the widget's sandbox opens this one
    /// folder, read only (`Bundle/Widget.entitlements` holds the same path): it
    /// holds nothing else, and the database next to it stays out of reach.
    /// The home comes from the account: in the widget's sandbox, the usual
    /// calls answer with the sandbox's own folder.
    public static var sharedFile: URL {
        let home = getpwuid(getuid())?.pointee.pw_dir.map { String(cString: $0) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home, isDirectory: true)
            .appending(path: "Library/Application Support/Token Meter/Widget", directoryHint: .isDirectory)
            .appending(path: fileName, directoryHint: .notDirectory)
    }

    public static func read(from url: URL) -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    public func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
