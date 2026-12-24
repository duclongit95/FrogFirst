import Foundation
import SwiftData
import FrogCore

// SwiftData storage. Ids are strings (imported Mongo ObjectIds are kept as-is) and references
// between records are plain id strings, mirroring the JSON backup format.

@Model final class GoalItem {
    @Attribute(.unique) var uid: String
    var title: String
    var details: String = ""
    var horizon: String = "quarter"
    var keyArea: String = ""
    var priority: Int = 2
    var deadline: Date?
    var color: String = "#3FA34D"
    var status: String = "active"
    var sample: Bool = false
    var createdAt: Date = Date()

    init(uid: String = Backup.newId(), title: String) { self.uid = uid; self.title = title }
}

@Model final class TaskItem {
    @Attribute(.unique) var uid: String
    var title: String
    var details: String = ""
    var goalId: String?
    var keyArea: String = ""
    var parentId: String?
    var abcdeRaw: String?
    var abcdeRank: Int?
    var consequence: String = ""
    var impact: Int = 5
    var effort: Int = 5
    var quadrantRaw: String?
    var dueDate: Date?
    var plannedDate: String?
    var blockStart: String?
    var blockEnd: String?
    var estimateMin: Int?
    var statusRaw: String = "todo"
    var completedAt: Date?
    var frogDate: String?
    var order: Double = 0
    var tags: [String] = []
    var pomodoros: Int = 0
    var workdir: String = ""
    var sample: Bool = false
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var projectId: String?

    init(uid: String = Backup.newId(), title: String) { self.uid = uid; self.title = title }

    var abcde: Abcde? { get { abcdeRaw.flatMap(Abcde.init(rawValue:)) } set { abcdeRaw = newValue?.rawValue } }
    var quadrant: Quadrant? { get { quadrantRaw.flatMap(Quadrant.init(rawValue:)) } set { quadrantRaw = newValue?.rawValue } }
    var status: TaskStatus { get { TaskStatus(rawValue: statusRaw) ?? .todo } set { statusRaw = newValue.rawValue } }

    var ptask: PTask {
        PTask(id: uid, title: title, status: status, abcde: abcde, abcdeRank: abcdeRank, impact: Double(impact),
              effort: Double(effort), goal: goalId, parent: parentId, dueDate: dueDate, quadrant: quadrant)
    }
}

@Model final class TimeLogItem {
    @Attribute(.unique) var uid: String
    var taskId: String?
    var start: Date
    var end: Date?
    var kindRaw: String = "free"
    var pomodoroCompleted: Bool = false
    var interruptions: Int = 0
    var note: String = ""

    init(uid: String = Backup.newId(), taskId: String?, start: Date) { self.uid = uid; self.taskId = taskId; self.start = start }
    var kind: LogKind { get { LogKind(rawValue: kindRaw) ?? .free } set { kindRaw = newValue.rawValue } }
}

@Model final class AgentRunItem {
    @Attribute(.unique) var uid: String
    var taskId: String?
    var agentId: String
    var agentName: String = ""
    var mode: String = "auto"
    var allowWrite: Bool = false
    var workdir: String = ""
    var prompt: String = ""
    var status: String = "queued"
    var output: String = ""
    var hint: String = ""
    var error: String = ""
    var startedAt: Date?
    var endedAt: Date?
    var createdAt: Date = Date()
    var projectId: String?
    var promptId: String?
    var branch: String = "" // git branch created for a write run
    var baseBranch: String = "" // branch to return to when the AI changes are discarded
    var gitOutcome: String = "" // kept | discarded
    var verifyResult: String = "" // Markdown of the acceptance check
    var summarized: Bool = false // written to the project log
    var stepIds: [String] = [] // open sub-tasks sent as numbered steps (delegated tasks)
    var stepsDoneIds: [String] = [] // sub-tasks the agent reported as done (ticked automatically)
    var gitNote: String = "" // why no ai/ branch was created

    init(uid: String = Backup.newId(), taskId: String?, agentId: String) { self.uid = uid; self.taskId = taskId; self.agentId = agentId }
}

@Model final class IdeaItem {
    @Attribute(.unique) var uid: String
    var title: String
    var pitch: String = ""
    var fit: String = ""
    var revenueModel: String = ""
    var potential: String = "medium"
    var effort: String = "m"
    var hoursPerWeek: Int?
    var timeToFirstRevenue: String = ""
    var startupCost: String = ""
    var anonymity: String = ""
    var firstSteps: [String] = []
    var risks: [String] = []
    var status: String = "new"
    var goalId: String?
    var agent: String = "claude"
    var createdAt: Date = Date()

    init(uid: String = Backup.newId(), title: String) { self.uid = uid; self.title = title }
}

/// One version of the AI day plan for a date.
@Model final class AIPlanItem {
    @Attribute(.unique) var uid: String
    var date: String
    var version: Int = 1
    var status: String = "generating" // generating | ready | failed | accepted | superseded | cancelled
    var trigger: String = "manual" // manual | auto | regenerate
    var agent: String = "claude"
    var note: String = ""
    var feedback: String = ""
    var basedOn: String?
    var prompt: String = ""
    var raw: String = ""
    var planData: Data?
    var keysData: Data?
    var error: String = ""
    var hint: String = ""
    var startedAt: Date = Date()
    var finishedAt: Date?
    var acceptedAt: Date?

    init(uid: String = Backup.newId(), date: String) { self.uid = uid; self.date = date }

    var plan: DayPlan? { planData.flatMap { try? JSONDecoder().decode(DayPlan.self, from: $0) } }
    var keys: PlanKeys? { keysData.flatMap { try? JSONDecoder().decode(PlanKeys.self, from: $0) } }
}

@Model final class ProjectItem {
    @Attribute(.unique) var uid: String
    var name: String
    var details: String = ""
    var folder: String = ""
    var status: String = "active" // active | paused | done | archived
    var color: String = "#2563EB"
    var icon: String = "📁"
    var notes: String = ""
    var risk: String = "internal" // lab | internal | production
    var links: [String] = []
    var attachments: [String] = []
    var goalId: String?
    var contextSummary: String = ""
    var contextAt: Date?
    var sample: Bool = false
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var lastActivityAt: Date = Date()
    var lastReviewAt: Date?
    var inbox: [String] = [] // quick-captured notes waiting to be processed

    init(uid: String = Backup.newId(), name: String) { self.uid = uid; self.name = name }
}

@Model final class MilestoneItem {
    @Attribute(.unique) var uid: String
    var projectId: String
    var title: String
    var due: Date?
    var done: Bool = false
    var order: Double = 0
    init(uid: String = Backup.newId(), projectId: String, title: String) { self.uid = uid; self.projectId = projectId; self.title = title }
}

@Model final class PromptItem {
    @Attribute(.unique) var uid: String
    var projectId: String?
    var title: String
    var request: String = ""
    var target: String = "claude-code" // claude-code | agy | devin | chatgpt | generic
    var prompt: String = ""
    var agent: String = "claude"
    var status: String = "draft" // draft | saved | used
    var criteria: [String] = []
    var assumptions: [String] = []
    var questions: [String] = []
    var version: Int = 1
    var parentId: String?
    var isTemplate: Bool = false
    var raw: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var lastUsedAt: Date?
    init(uid: String = Backup.newId(), projectId: String?, title: String) { self.uid = uid; self.projectId = projectId; self.title = title }
}

@Model final class ProjectLogItem {
    @Attribute(.unique) var uid: String
    var projectId: String
    var kind: String = "note" // note | run | review | commit | capture | analysis
    var title: String = ""
    var body: String = ""
    /// Raw AI JSON (analysis entries) so the result can be shown again later.
    var raw: String = ""
    /// Analysis entries: "" pending | "applied" | "superseded".
    var state: String = ""
    var runId: String?
    var createdAt: Date = Date()
    init(uid: String = Backup.newId(), projectId: String) { self.uid = uid; self.projectId = projectId }
}

enum Schema1 {
    static let models: [any PersistentModel.Type] = [GoalItem.self, TaskItem.self, TimeLogItem.self, AgentRunItem.self, IdeaItem.self,
                                                     AIPlanItem.self, ProjectItem.self, MilestoneItem.self, PromptItem.self,
                                                     ProjectLogItem.self]
}
