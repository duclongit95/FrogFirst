import Foundation
import SwiftData
import FrogCore
import Observation

/// Where FrogFirst keeps its files. Everything lives inside the project folder that built the app
/// (`FrogFirstProjectDir` in Info.plist, written by make-app.sh): `<project>/data` and `<project>/backups`.
/// Data from the old location (`~/Library/Application Support/FrogFirst`) is copied over once, then removed there.
enum DataLocation {
    static let legacy: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("FrogFirst", isDirectory: true)

    /// The FrogFirst project folder, if the app was built by make-app.sh and the folder still exists.
    static let projectDir: URL? = {
        guard let path = Bundle.main.object(forInfoDictionaryKey: "FrogFirstProjectDir") as? String, !path.isEmpty else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }()

    static let dir: URL = {
        let fm = FileManager.default
        let d = projectDir?.appendingPathComponent("data", isDirectory: true) ?? legacy
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        if d.standardizedFileURL != legacy.standardizedFileURL { migrate(to: d) }
        return d
    }()

    /// Copies database, settings, Pomodoro state and plans from the legacy folder (only when `dest` has no database yet),
    /// and deletes the originals only after every copy succeeded. Backups are moved by AutoBackupController.
    private static func migrate(to dest: URL) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: legacy.path),
              names.contains(where: { $0.hasPrefix("FrogFirst.store") }),
              !fm.fileExists(atPath: dest.appendingPathComponent("FrogFirst.store").path) else { return }
        let items = names.filter { $0 != "backups" && $0 != ".DS_Store" }
        var copied: [URL] = []
        for name in items {
            let from = legacy.appendingPathComponent(name), to = dest.appendingPathComponent(name)
            do {
                if fm.fileExists(atPath: to.path) { try fm.removeItem(at: to) }
                try fm.copyItem(at: from, to: to)
                copied.append(from)
            } catch {
                NSLog("FrogFirst data migration failed at \(name): \(error) — keeping the old folder")
                return
            }
        }
        for url in copied { try? fm.removeItem(at: url) }
        removeLegacyIfEmpty()
    }

    static func removeLegacyIfEmpty() {
        let fm = FileManager.default
        if let rest = try? fm.contentsOfDirectory(atPath: legacy.path), rest.allSatisfy({ $0 == ".DS_Store" }) {
            try? fm.removeItem(at: legacy)
        }
    }
}

/// Owns the SwiftData container and the settings file; the single entry point for data operations.
@MainActor @Observable
final class AppStore {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }
    var settings: BSettings { didSet { saveSettings() } }
    /// Bumped after bulk changes (import, delete) so views re-query.
    var revision = 0
    /// Hooks set by feature controllers (Pomodoro) so task operations stay decoupled.
    @ObservationIgnored var onTaskDone: ((String) -> Void)?
    @ObservationIgnored var onManualTimerStart: (() -> Void)?

    /// Folder holding the database, settings and Pomodoro state: `<project>/data` (see `DataLocation`).
    nonisolated static var supportDir: URL { DataLocation.dir }
    private static var settingsURL: URL { supportDir.appendingPathComponent("settings.json") }

    init(inMemory: Bool = false) {
        let schema = Schema(Schema1.models)
        let config = inMemory
            ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            : ModelConfiguration(schema: schema, url: Self.supportDir.appendingPathComponent("FrogFirst.store"))
        do {
            container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Cannot open the FrogFirst database: \(error)")
        }
        settings = (try? Data(contentsOf: Self.settingsURL)).flatMap(BSettings.fromJSON) ?? BSettings()
    }

    private func saveSettings() {
        try? settings.json().write(to: Self.settingsURL, options: .atomic)
    }

    func save() {
        do { try context.save() } catch { NSLog("FrogFirst save failed: \(error)") }
    }

    // MARK: queries

    func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    func count<T: PersistentModel>(_ type: T.Type) -> Int { (try? context.fetchCount(FetchDescriptor<T>())) ?? 0 }

    struct Counts: Equatable { var goals = 0, tasks = 0, timelogs = 0, runs = 0, ideas = 0 }
    var counts: Counts {
        _ = revision
        return Counts(goals: count(GoalItem.self), tasks: count(TaskItem.self), timelogs: count(TimeLogItem.self),
                      runs: count(AgentRunItem.self), ideas: count(IdeaItem.self))
    }

    // MARK: backup

    func exportBackup() throws -> Data {
        var b = BackupData()
        b.settings = settings
        b.goals = all(GoalItem.self).map(\.backup)
        b.tasks = all(TaskItem.self).map(\.backup)
        b.logs = all(TimeLogItem.self).map(\.backup)
        b.runs = all(AgentRunItem.self).map(\.backup)
        b.ideas = all(IdeaItem.self).map(\.backup)
        var pd = ProjectData()
        pd.projects = all(ProjectItem.self).map(\.backup)
        pd.milestones = all(MilestoneItem.self).map(\.backup)
        pd.prompts = all(PromptItem.self).map(\.backup)
        pd.logs = all(ProjectLogItem.self).map(\.backup)
        b.projectData = pd
        return try Backup.export(b)
    }

    /// Replaces all data with the backup's content. Returns the import report.
    @discardableResult
    func restore(_ data: Data) throws -> BackupReport {
        let b = try Backup.parse(data)
        try context.delete(model: GoalItem.self)
        try context.delete(model: TaskItem.self)
        try context.delete(model: TimeLogItem.self)
        try context.delete(model: AgentRunItem.self)
        if b.ideas != nil { try context.delete(model: IdeaItem.self) }
        if b.projectData != nil {
            try context.delete(model: ProjectItem.self); try context.delete(model: MilestoneItem.self)
            try context.delete(model: PromptItem.self); try context.delete(model: ProjectLogItem.self)
        }
        try context.save()
        b.goals.forEach { context.insert(GoalItem($0)) }
        b.tasks.forEach { context.insert(TaskItem($0)) }
        b.logs.forEach { context.insert(TimeLogItem($0)) }
        b.runs.forEach { context.insert(AgentRunItem($0)) }
        b.ideas?.forEach { context.insert(IdeaItem($0)) }
        if let pd = b.projectData {
            pd.projects.forEach { context.insert(ProjectItem($0)) }
            pd.milestones.forEach { context.insert(MilestoneItem($0)) }
            pd.prompts.forEach { context.insert(PromptItem($0)) }
            pd.logs.forEach { context.insert(ProjectLogItem($0)) }
        }
        try context.save()
        if let s = b.settings { settings = s }
        revision += 1
        return b.report
    }
}
