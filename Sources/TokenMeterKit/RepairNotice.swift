import Foundation

/// What the app tells the person after a damaged database was replaced (P-015).
public struct RepairNotice: Sendable, Equatable, Codable {
    /// When it happened.
    public var at: Date
    /// The day of the copy that took its place; nil when no copy could be
    /// used and the database was made again from the logs alone.
    public var backupDay: String?

    public init(at: Date, backupDay: String?) {
        self.at = at
        self.backupDay = backupDay
    }

    /// The sentence the app shows.
    public func message(lang: Lang = .current) -> String {
        if let text = backupDay, let day = Backups.day(text) {
            let date = Formats.dayMonthYear(day, lang: lang)
            return lang.text("Token Meter’s database was damaged. It was replaced with the backup of \(date), then completed from the agents’ logs.",
                             comment: "Banner after a damaged database was repaired. The hole is a date, like September 2, 2026")
        }
        return lang.text("Token Meter’s database was damaged and no backup could be used. It was rebuilt from the agents’ logs: days they had already deleted are missing.",
                         comment: "Banner after a damaged database was rebuilt without a backup")
    }

    static let metaKey = "repair_notice"

    var json: String { String(decoding: (try? JSONEncoder().encode(self)) ?? Data(), as: UTF8.self) }
    static func from(json: String?) -> RepairNotice? {
        json.flatMap { try? JSONDecoder().decode(RepairNotice.self, from: Data($0.utf8)) }
    }
}
