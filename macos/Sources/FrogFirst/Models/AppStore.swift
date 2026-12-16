import Foundation
import SwiftData
import FrogCore
import Observation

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

    nonisolated static var supportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("FrogFirst", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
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
