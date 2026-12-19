import Foundation
import Observation
import FrogCore

/// Writes one JSON backup per day into the backup folder from Settings (default `~/Desktop/Projects/FrogFirst/backups`)
/// on launch and when the day changes, and keeps only the most recent automatic backups.
/// Never deletes files it did not name. Backups from the old location (`<Application Support>/FrogFirst/backups`) are moved over.
@MainActor @Observable
final class AutoBackupController {
    @ObservationIgnored private let store: AppStore
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observer: NSObjectProtocol?
    /// Day of the last attempt, so a failing write is retried once per day (or via "Back up now"), not every tick.
    @ObservationIgnored private var attemptedDay: String?

    private(set) var lastBackupAt: Date?
    private(set) var lastFile: URL?
    private(set) var lastError: String?

    /// Where backups lived before they were moved next to the project.
    nonisolated static var legacyFolder: URL {
        DataLocation.legacy.appendingPathComponent(AutoBackup.folderName, isDirectory: true)
    }

    /// Current backup folder (from Settings, `~` expanded).
    var folder: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let raw = store.settings.backupFolder.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty || raw == BSettings().backupFolder, let project = DataLocation.projectDir {
            return project.appendingPathComponent(AutoBackup.folderName, isDirectory: true)
        }
        let path = PathRules.expand(raw.isEmpty ? BSettings().backupFolder : raw, home: home)
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    init(store: AppStore) {
        self.store = store
        moveFiles(from: Self.legacyFolder)
        DataLocation.removeLegacyIfEmpty()
        refreshLatest()
        runIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.runIfDue() }
        }
        observer = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.runIfDue() }
        }
    }

    /// Backs up when today's automatic file does not exist yet.
    func runIfDue() {
        let today = Day.ymd()
        guard attemptedDay != today else { return }
        attemptedDay = today
        guard AutoBackup.isDue(existing: fileNames(), today: today) else { return }
        run(day: today)
    }

    /// Writes (or overwrites) today's automatic backup now.
    func runNow() {
        attemptedDay = Day.ymd()
        run(day: attemptedDay!)
    }

    /// Changes the backup folder and moves the existing backups into it.
    func changeFolder(to path: String) {
        let old = folder
        store.settings.backupFolder = path
        if old.standardizedFileURL != folder.standardizedFileURL { moveFiles(from: old) }
        refreshLatest()
    }

    /// Moves every regular file from `source` into the current folder (never overwrites), then removes `source` if empty.
    private func moveFiles(from source: URL) {
        let fm = FileManager.default
        let dest = folder
        guard source.standardizedFileURL != dest.standardizedFileURL,
              let names = try? fm.contentsOfDirectory(atPath: source.path), !names.isEmpty else { return }
        do { try fm.createDirectory(at: dest, withIntermediateDirectories: true) } catch {
            lastError = error.localizedDescription; return
        }
        for name in names where name != ".DS_Store" {
            let from = source.appendingPathComponent(name), to = dest.appendingPathComponent(name)
            let values = try? from.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink != true, !fm.fileExists(atPath: to.path) else { continue }
            do { try fm.moveItem(at: from, to: to) } catch { NSLog("FrogFirst could not move backup \(name): \(error)") }
        }
        if let rest = try? fm.contentsOfDirectory(atPath: source.path), rest.allSatisfy({ $0 == ".DS_Store" }) {
            try? fm.removeItem(at: source)
        }
    }

    private func run(day: String) {
        let fm = FileManager.default
        let dir = folder
        let url = dir.appendingPathComponent(AutoBackup.fileName(for: day))
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try store.exportBackup()
            try data.write(to: url, options: .atomic)
            // read back from disk: a backup that cannot be restored is worse than none
            _ = try Backup.parse(Data(contentsOf: url))
            lastError = nil
            prune()
        } catch {
            lastError = error.localizedDescription
            NSLog("FrogFirst auto backup failed: \(error)")
        }
        refreshLatest()
    }

    /// Deletes only regular files whose names match the automatic backup pattern, beyond the newest 14.
    private func prune() {
        let fm = FileManager.default
        for name in AutoBackup.filesToPrune(fileNames()) {
            let url = folder.appendingPathComponent(name)
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
            do { try fm.removeItem(at: url) } catch { NSLog("FrogFirst could not prune \(name): \(error)") }
        }
    }

    private func fileNames() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    private func refreshLatest() {
        guard let day = AutoBackup.latestDay(fileNames()) else { lastFile = nil; lastBackupAt = nil; return }
        let url = folder.appendingPathComponent(AutoBackup.fileName(for: day))
        lastFile = url
        lastBackupAt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
}
