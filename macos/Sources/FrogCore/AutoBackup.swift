import Foundation

/// Daily automatic JSON backups: naming, "is one due?" and retention.
/// Only files named exactly `frogfirst-auto-YYYY-MM-DD.json` are treated as automatic backups,
/// so manual exports and any other file in the folder are never pruned.
public enum AutoBackup {
    public static let folderName = "backups"
    public static let prefix = "frogfirst-auto-"
    public static let suffix = ".json"
    public static let defaultKeep = 14

    /// File name of the automatic backup for a day (YYYY-MM-DD).
    public static func fileName(for day: String) -> String { prefix + day + suffix }

    /// The day (YYYY-MM-DD) encoded in an automatic backup file name, or nil when the name is not one.
    public static func day(of fileName: String) -> String? {
        guard fileName.hasPrefix(prefix), fileName.hasSuffix(suffix) else { return nil }
        let mid = String(fileName.dropFirst(prefix.count).dropLast(suffix.count))
        // round-trip rejects impossible dates such as 2026-13-40
        guard Day.isYmd(mid), let d = Day.parse(mid), Day.ymd(d) == mid else { return nil }
        return mid
    }

    public static func isAutoBackup(_ fileName: String) -> Bool { day(of: fileName) != nil }

    /// True when no automatic backup exists yet for `today`.
    public static func isDue(existing fileNames: [String], today: String) -> Bool {
        !fileNames.contains(fileName(for: today))
    }

    /// Most recent backup day among the automatic backup files, if any.
    public static func latestDay(_ fileNames: [String]) -> String? {
        fileNames.compactMap { Self.day(of: $0) }.max()
    }

    /// Automatic backup files to delete so only the `keep` most recent days remain.
    /// Non-automatic files are never returned.
    public static func filesToPrune(_ fileNames: [String], keep: Int = defaultKeep) -> [String] {
        let autos = Set(fileNames.filter { Self.isAutoBackup($0) }).sorted { Self.day(of: $0)! > Self.day(of: $1)! }
        return Array(autos.dropFirst(max(0, keep)))
    }
}
