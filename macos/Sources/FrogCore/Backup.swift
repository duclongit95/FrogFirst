import Foundation

// JSON backup format shared with the web/Windows builds:
//   { app: "FrogFirst", version: 1, settings, goals, tasks, timelogs, runs, ideas? }
// Parsing is lenient: ids may be `_id`, `id` or {$oid}; invalid fields fall back to defaults;
// references to missing goals/tasks become nil; records without a title are skipped.

public struct BGoal: Equatable, Sendable {
    public var id: String
    public var title: String
    public var description = ""
    public var horizon = "quarter" // year | quarter | month | week
    public var keyArea = ""
    public var priority = 2
    public var deadline: Date?
    public var color = "#3FA34D"
    public var status = "active" // active | achieved | dropped
    public var sample = false
    public var createdAt: Date?
    public init(id: String, title: String) { self.id = id; self.title = title }
}

public struct BTask: Equatable, Sendable {
    public var id: String
    public var title: String
    public var description = ""
    public var goal: String?
    public var keyArea = ""
    public var parent: String?
    public var abcde: Abcde?
    public var abcdeRank: Int?
    public var consequence = ""
    public var impact = 5
    public var effort = 5
    public var quadrant: Quadrant?
    public var dueDate: Date?
    public var plannedDate: String?
    public var blockStart: String?
    public var blockEnd: String?
    public var estimateMin: Int?
    public var status: TaskStatus = .todo
    public var completedAt: Date?
    public var frogDate: String?
    public var order = 0.0
    public var tags: [String] = []
    public var pomodoros = 0
    public var workdir = ""
    public var sample = false
    public var createdAt: Date?
    public var project: String?
    public init(id: String, title: String) { self.id = id; self.title = title }
}

public struct BLog: Equatable, Sendable {
    public var id: String
    public var task: String?
    public var start: Date
    public var end: Date?
    public var kind: LogKind = .free
    public var pomodoroCompleted = false
    public var interruptions = 0
    public var note = ""
    public init(id: String, start: Date) { self.id = id; self.start = start }
}

public struct BRun: Equatable, Sendable {
    public var id: String
    public var task: String?
    public var agentId: String
    public var agentName = ""
    public var mode = "auto" // auto | handoff
    public var allowWrite = false
    public var workdir = ""
    public var prompt = ""
    public var status = "completed" // queued | running | handoff | completed | failed | cancelled
    public var output = ""
    public var hint = ""
    public var error = ""
    public var startedAt: Date?
    public var endedAt: Date?
    public var createdAt: Date?
    public var project: String?
    public var promptId: String?
    public init(id: String, agentId: String) { self.id = id; self.agentId = agentId }
}

public struct BIdea: Equatable, Sendable {
    public var id: String
    public var title: String
    public var pitch = "", fit = "", revenueModel = ""
    public var potential = "medium" // low | medium | high
    public var effort = "m" // s | m | l
    public var hoursPerWeek: Int?
    public var timeToFirstRevenue = "", startupCost = "", anonymity = ""
    public var firstSteps: [String] = []
    public var risks: [String] = []
    public var status = "new" // new | saved | dismissed | converted
    public var goal: String?
    public var agent = "claude"
    public var createdAt: Date?
    public init(id: String, title: String) { self.id = id; self.title = title }
}

/// All user settings with the web version's defaults and validation ranges.
public struct BSettings: Equatable, Sendable {
    public var language = "vi"
    public var urgentDays = 2
    public var focusMinutes = 90
    public var keyAreas = ["Hạ tầng mạng", "Microsoft 365", "Bảo mật", "Học tập", "Gia đình"]
    public var defaultWorkdir = "~/Desktop/Projects"
    public var recentWorkdirs: [String] = []
    public var pomodoroWork = 25
    public var pomodoroShortBreak = 5
    public var pomodoroLongBreak = 15
    public var pomodoroLongEvery = 4
    public var pomodoroAutoBreak = true
    public var pomodoroSound = true
    public var aiPlanAuto = false
    public var aiPlanTime = "07:30"
    public var aiPlanModel = ""
    public var devinModel = DevinModels.defaultModel
    public var aiAutoAgent = "claude"
    public var aiPlanCapacityMin = 360
    public var workdayStart = "08:30"
    public var eveningReminder = true
    public var eveningReminderTime = "17:30"
    public var ideaProfile = ""
    public var ideaKeyArea = "Kiếm thêm thu nhập"
    public var ideaComputerOnly = true
    public var ideaAnonymous = true
    public var ideaCapital = "Có thể bỏ thêm vốn nếu đáng"
    public var allowedRoots = ["~/Desktop/Projects"]
    /// Folder for the daily automatic backups (and the default place for manual exports).
    public var backupFolder = "~/Desktop/Projects/FrogFirst/backups"
    public init() {}

    /// JSON-ready dictionary (same keys as the web version).
    public var dictionary: [String: Any] {
        [
            "language": language, "urgentDays": urgentDays, "focusMinutes": focusMinutes, "keyAreas": keyAreas,
            "defaultWorkdir": defaultWorkdir, "recentWorkdirs": recentWorkdirs,
            "pomodoroWork": pomodoroWork, "pomodoroShortBreak": pomodoroShortBreak, "pomodoroLongBreak": pomodoroLongBreak,
            "pomodoroLongEvery": pomodoroLongEvery, "pomodoroAutoBreak": pomodoroAutoBreak, "pomodoroSound": pomodoroSound,
            "aiPlanAuto": aiPlanAuto, "aiPlanTime": aiPlanTime, "aiPlanModel": aiPlanModel,
            "devinModel": devinModel, "aiAutoAgent": aiAutoAgent, "aiPlanCapacityMin": aiPlanCapacityMin,
            "workdayStart": workdayStart, "eveningReminder": eveningReminder, "eveningReminderTime": eveningReminderTime,
            "ideaProfile": ideaProfile, "ideaKeyArea": ideaKeyArea, "ideaComputerOnly": ideaComputerOnly,
            "ideaAnonymous": ideaAnonymous, "ideaCapital": ideaCapital, "allowedRoots": allowedRoots,
            "backupFolder": backupFolder,
        ]
    }

    public static func fromJSON(_ data: Data) -> BSettings? {
        guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return Backup.settings(d)
    }

    public func json() -> Data {
        (try? JSONSerialization.data(withJSONObject: dictionary, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }

    public var pomoConfig: PomoConfig {
        PomoConfig(work: Double(pomodoroWork), short: Double(pomodoroShortBreak), long: Double(pomodoroLongBreak),
                   longEvery: pomodoroLongEvery, autoBreak: pomodoroAutoBreak)
    }
}

public struct BackupReport: Equatable, Sendable {
    public var goals = 0, tasks = 0, timelogs = 0, runs = 0, ideas = 0, skipped = 0
}

public struct BackupData: Sendable {
    public var settings: BSettings?
    public var goals: [BGoal] = []
    public var tasks: [BTask] = []
    public var logs: [BLog] = []
    public var runs: [BRun] = []
    public var ideas: [BIdea]? // nil when the backup has no `ideas` key (Windows builds)
    public var projectData: ProjectData? // nil when the backup has no `projects` key
    public var report = BackupReport()
    public init() {}
}

public enum BackupError: Error, Equatable, LocalizedError {
    case notJSON, notFrogFirst, unsupportedVersion(Int)
    public var errorDescription: String? {
        switch self {
        case .notJSON: return "The file is not valid JSON."
        case .notFrogFirst: return "Not a FrogFirst backup (missing app: \"FrogFirst\")."
        case .unsupportedVersion(let v): return "Unsupported backup version \(v)."
        }
    }
}

public enum Backup {
    public static func newId() -> String { UUID().uuidString.lowercased() }

    // MARK: parse

    public static func parse(_ data: Data) throws -> BackupData {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw BackupError.notJSON }
        guard J.str(root["app"]) == "FrogFirst" else { throw BackupError.notFrogFirst }
        let version = J.int(root["version"]) ?? 1
        if version > 1 { throw BackupError.unsupportedVersion(version) }

        var out = BackupData()
        let list = { (k: String) in (root[k] as? [Any] ?? []).compactMap { $0 as? [String: Any] } }
        if let s = root["settings"] as? [String: Any] { out.settings = settings(s) }

        out.goals = list("goals").compactMap(Self.goal)
        let goalIds = Set(out.goals.map(\.id))
        out.tasks = list("tasks").compactMap(Self.task)
        let taskIds = Set(out.tasks.map(\.id))
        for i in out.tasks.indices {
            if let g = out.tasks[i].goal, !goalIds.contains(g) { out.tasks[i].goal = nil }
            if let p = out.tasks[i].parent, !taskIds.contains(p) || p == out.tasks[i].id { out.tasks[i].parent = nil }
        }
        out.logs = list("timelogs").compactMap(Self.log)
        for i in out.logs.indices { if let t = out.logs[i].task, !taskIds.contains(t) { out.logs[i].task = nil } }
        let rawRuns = root["runs"] != nil ? list("runs") : list("agentruns")
        out.runs = rawRuns.compactMap(Self.run)
        for i in out.runs.indices { if let t = out.runs[i].task, !taskIds.contains(t) { out.runs[i].task = nil } }
        if root["ideas"] is [Any] {
            out.ideas = list("ideas").compactMap(Self.idea)
            for i in out.ideas!.indices { if let g = out.ideas![i].goal, !goalIds.contains(g) { out.ideas![i].goal = nil } }
        }

        out.projectData = projectData(root)
        let projectIds = Set(out.projectData?.projects.map(\.id) ?? [])
        for i in out.tasks.indices { if let p = out.tasks[i].project, !projectIds.contains(p) { out.tasks[i].project = nil } }
        for i in out.runs.indices { if let p = out.runs[i].project, !projectIds.contains(p) { out.runs[i].project = nil } }
        let total = list("goals").count + list("tasks").count + list("timelogs").count + rawRuns.count + list("ideas").count
        out.report = BackupReport(goals: out.goals.count, tasks: out.tasks.count, timelogs: out.logs.count,
                                  runs: out.runs.count, ideas: out.ideas?.count ?? 0, skipped: 0)
        let kept = out.goals.count + out.tasks.count + out.logs.count + out.runs.count + (out.ideas?.count ?? 0)
        out.report.skipped = total - kept
        return out
    }

    static func docId(_ d: [String: Any]) -> String { J.id(d["_id"] ?? d["id"]) ?? newId() }
    static func title(_ d: [String: Any]) -> String? {
        guard let t = J.str(d["title"])?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }
    static func oneOf(_ v: Any?, _ allowed: [String], _ fallback: String) -> String {
        guard let s = J.str(v), allowed.contains(s) else { return fallback }
        return s
    }
    static func ranged(_ v: Any?, _ lo: Int, _ hi: Int, _ fallback: Int) -> Int {
        guard let n = J.int(v), n >= lo, n <= hi else { return fallback }
        return n
    }

    static func goal(_ d: [String: Any]) -> BGoal? {
        guard let t = title(d) else { return nil }
        var g = BGoal(id: docId(d), title: t)
        g.description = J.str(d["description"]) ?? ""
        g.horizon = oneOf(d["horizon"], ["year", "quarter", "month", "week"], "quarter")
        g.keyArea = J.str(d["keyArea"]) ?? ""
        g.priority = ranged(d["priority"], 1, 3, 2)
        g.deadline = J.date(d["deadline"])
        g.color = J.str(d["color"]).flatMap { $0.hasPrefix("#") ? $0 : nil } ?? "#3FA34D"
        g.status = oneOf(d["status"], ["active", "achieved", "dropped"], "active")
        g.sample = J.bool(d["sample"]) ?? false
        g.createdAt = J.date(d["createdAt"])
        return g
    }

    static func task(_ d: [String: Any]) -> BTask? {
        guard let t = title(d) else { return nil }
        var x = BTask(id: docId(d), title: t)
        x.description = J.str(d["description"]) ?? ""
        x.goal = J.id(d["goal"])
        x.keyArea = J.str(d["keyArea"]) ?? ""
        x.parent = J.id(d["parent"])
        x.abcde = J.str(d["abcde"]).flatMap(Abcde.init(rawValue:))
        x.abcdeRank = J.int(d["abcdeRank"]).flatMap { $0 >= 1 ? $0 : nil }
        x.consequence = J.str(d["consequence"]) ?? ""
        x.impact = ranged(d["impact"], 1, 10, 5)
        x.effort = ranged(d["effort"], 1, 10, 5)
        x.quadrant = J.str(d["quadrant"]).flatMap(Quadrant.init(rawValue:))
        x.dueDate = J.date(d["dueDate"])
        x.plannedDate = J.str(d["plannedDate"]).flatMap { Day.isYmd($0) ? $0 : nil }
        if let tb = d["timeBlock"] as? [String: Any], let s = J.str(tb["start"]), let e = J.str(tb["end"]),
           HM.isValid(s), HM.isValid(e) { x.blockStart = s; x.blockEnd = e }
        x.estimateMin = J.int(d["estimateMin"]).flatMap { $0 >= 0 ? $0 : nil }
        x.status = J.str(d["status"]).flatMap(TaskStatus.init(rawValue:)) ?? .todo
        x.completedAt = J.date(d["completedAt"])
        x.frogDate = J.str(d["frogDate"]).flatMap { Day.isYmd($0) ? $0 : nil }
        x.order = J.num(d["order"]) ?? 0
        x.tags = J.strings(d["tags"])
        x.pomodoros = max(0, J.int(d["pomodoros"]) ?? 0)
        x.workdir = J.str(d["workdir"]) ?? ""
        x.sample = J.bool(d["sample"]) ?? false
        x.createdAt = J.date(d["createdAt"])
        x.project = J.id(d["project"])
        return x
    }

    static func log(_ d: [String: Any]) -> BLog? {
        guard let start = J.date(d["start"]) else { return nil }
        var l = BLog(id: docId(d), start: start)
        l.task = J.id(d["task"])
        l.end = J.date(d["end"])
        l.kind = J.str(d["kind"]).flatMap(LogKind.init(rawValue:)) ?? .free
        l.pomodoroCompleted = J.bool(d["pomodoroCompleted"]) ?? false
        l.interruptions = max(0, J.int(d["interruptions"]) ?? 0)
        l.note = J.str(d["note"]) ?? ""
        return l
    }

    static func run(_ d: [String: Any]) -> BRun? {
        guard let agent = J.str(d["agentId"]), !agent.isEmpty else { return nil }
        var r = BRun(id: docId(d), agentId: agent)
        r.task = J.id(d["task"])
        r.agentName = J.str(d["agentName"]) ?? ""
        r.mode = oneOf(d["mode"], ["auto", "handoff"], "auto")
        r.allowWrite = J.bool(d["allowWrite"]) ?? false
        r.workdir = J.str(d["workdir"]) ?? ""
        r.prompt = J.str(d["prompt"]) ?? ""
        r.status = oneOf(d["status"], ["queued", "running", "handoff", "completed", "failed", "cancelled"], "completed")
        // runs cannot still be live after an import
        if ["queued", "running", "handoff"].contains(r.status) { r.status = "cancelled" }
        r.output = J.str(d["output"]) ?? ""
        r.hint = J.str(d["hint"]) ?? ""
        r.error = J.str(d["error"]) ?? ""
        r.startedAt = J.date(d["startedAt"])
        r.endedAt = J.date(d["endedAt"])
        r.createdAt = J.date(d["createdAt"])
        r.project = J.id(d["project"]); r.promptId = J.id(d["promptId"])
        return r
    }

    static func idea(_ d: [String: Any]) -> BIdea? {
        guard let t = title(d) else { return nil }
        var i = BIdea(id: docId(d), title: t)
        i.pitch = J.str(d["pitch"]) ?? ""; i.fit = J.str(d["fit"]) ?? ""; i.revenueModel = J.str(d["revenueModel"]) ?? ""
        i.potential = oneOf(d["potential"], ["low", "medium", "high"], "medium")
        i.effort = oneOf(d["effort"], ["s", "m", "l"], "m")
        i.hoursPerWeek = J.int(d["hoursPerWeek"])
        i.timeToFirstRevenue = J.str(d["timeToFirstRevenue"]) ?? ""
        i.startupCost = J.str(d["startupCost"]) ?? ""
        i.anonymity = J.str(d["anonymity"]) ?? ""
        i.firstSteps = J.strings(d["firstSteps"]); i.risks = J.strings(d["risks"])
        i.status = oneOf(d["status"], ["new", "saved", "dismissed", "converted"], "new")
        i.goal = J.id(d["goal"])
        i.agent = J.str(d["agent"]) ?? "claude"
        i.createdAt = J.date(d["createdAt"])
        return i
    }

    public static func settings(_ d: [String: Any]) -> BSettings {
        var s = BSettings()
        let def = BSettings()
        s.language = oneOf(d["language"], ["vi", "en"], def.language)
        s.urgentDays = ranged(d["urgentDays"], 0, 30, def.urgentDays)
        s.focusMinutes = ranged(d["focusMinutes"], 5, 240, def.focusMinutes)
        if d["keyAreas"] is [Any] { s.keyAreas = J.strings(d["keyAreas"]) }
        s.defaultWorkdir = J.str(d["defaultWorkdir"]).flatMap { $0.isEmpty ? nil : $0 } ?? def.defaultWorkdir
        s.recentWorkdirs = Array(J.strings(d["recentWorkdirs"]).prefix(8))
        s.backupFolder = J.str(d["backupFolder"]).flatMap { $0.isEmpty ? nil : $0 } ?? def.backupFolder
        s.pomodoroWork = ranged(d["pomodoroWork"], 1, 120, def.pomodoroWork)
        s.pomodoroShortBreak = ranged(d["pomodoroShortBreak"], 1, 60, def.pomodoroShortBreak)
        s.pomodoroLongBreak = ranged(d["pomodoroLongBreak"], 1, 90, def.pomodoroLongBreak)
        s.pomodoroLongEvery = ranged(d["pomodoroLongEvery"], 2, 12, def.pomodoroLongEvery)
        s.pomodoroAutoBreak = J.bool(d["pomodoroAutoBreak"]) ?? def.pomodoroAutoBreak
        s.pomodoroSound = J.bool(d["pomodoroSound"]) ?? def.pomodoroSound
        s.aiPlanAuto = J.bool(d["aiPlanAuto"]) ?? def.aiPlanAuto
        s.aiPlanTime = J.str(d["aiPlanTime"]).flatMap { HM.isValid($0) ? $0 : nil } ?? def.aiPlanTime
        s.aiPlanModel = J.str(d["aiPlanModel"]) ?? ""
        s.devinModel = J.str(d["devinModel"]) ?? def.devinModel
        s.aiAutoAgent = oneOf(d["aiAutoAgent"], ["claude", "agy", "devin"], def.aiAutoAgent)
        s.aiPlanCapacityMin = ranged(d["aiPlanCapacityMin"], 30, 960, def.aiPlanCapacityMin)
        s.workdayStart = J.str(d["workdayStart"]).flatMap { HM.isValid($0) ? $0 : nil } ?? def.workdayStart
        s.eveningReminder = J.bool(d["eveningReminder"]) ?? def.eveningReminder
        s.eveningReminderTime = J.str(d["eveningReminderTime"]).flatMap { HM.isValid($0) ? $0 : nil } ?? def.eveningReminderTime
        s.ideaProfile = J.str(d["ideaProfile"]) ?? ""
        s.ideaKeyArea = J.str(d["ideaKeyArea"]).flatMap { $0.isEmpty ? nil : $0 } ?? def.ideaKeyArea
        s.ideaComputerOnly = J.bool(d["ideaComputerOnly"]) ?? def.ideaComputerOnly
        s.ideaAnonymous = J.bool(d["ideaAnonymous"]) ?? def.ideaAnonymous
        s.ideaCapital = J.str(d["ideaCapital"]) ?? def.ideaCapital
        if d["allowedRoots"] is [Any] { s.allowedRoots = J.strings(d["allowedRoots"]) }
        return s
    }

    // MARK: export

    public static func export(_ b: BackupData, now: Date = Date()) throws -> Data {
        let settings = (b.settings ?? BSettings()).dictionary
        let d = J.isoString, n = J.orNull
        let goals: [[String: Any]] = b.goals.map { g in [
            "_id": g.id, "title": g.title, "description": g.description, "horizon": g.horizon, "keyArea": g.keyArea,
            "priority": g.priority, "deadline": d(g.deadline), "color": g.color, "status": g.status, "sample": g.sample,
            "createdAt": d(g.createdAt),
        ] }
        let tasks: [[String: Any]] = b.tasks.map { t in [
            "_id": t.id, "title": t.title, "description": t.description, "goal": n(t.goal), "keyArea": t.keyArea,
            "parent": n(t.parent), "abcde": n(t.abcde?.rawValue), "abcdeRank": n(t.abcdeRank), "consequence": t.consequence,
            "impact": t.impact, "effort": t.effort, "quadrant": n(t.quadrant?.rawValue), "dueDate": d(t.dueDate),
            "plannedDate": n(t.plannedDate),
            "timeBlock": (t.blockStart != nil && t.blockEnd != nil) ? ["start": t.blockStart!, "end": t.blockEnd!] as Any : NSNull(),
            "estimateMin": n(t.estimateMin), "status": t.status.rawValue, "completedAt": d(t.completedAt),
            "frogDate": n(t.frogDate), "order": t.order, "tags": t.tags, "pomodoros": t.pomodoros, "workdir": t.workdir,
            "sample": t.sample, "createdAt": d(t.createdAt), "project": n(t.project),
        ] }
        let logs: [[String: Any]] = b.logs.map { l in [
            "_id": l.id, "task": n(l.task), "start": d(l.start), "end": d(l.end), "kind": l.kind.rawValue,
            "pomodoroCompleted": l.pomodoroCompleted, "interruptions": l.interruptions, "note": l.note,
        ] }
        let runs: [[String: Any]] = b.runs.map { r in [
            "_id": r.id, "task": n(r.task), "agentId": r.agentId, "agentName": r.agentName, "mode": r.mode,
            "allowWrite": r.allowWrite, "workdir": r.workdir, "prompt": r.prompt, "status": r.status, "output": r.output,
            "hint": r.hint, "error": r.error, "startedAt": d(r.startedAt), "endedAt": d(r.endedAt), "createdAt": d(r.createdAt),
            "project": n(r.project), "promptId": n(r.promptId),
        ] }
        let ideas: [[String: Any]] = (b.ideas ?? []).map { i in [
            "_id": i.id, "title": i.title, "pitch": i.pitch, "fit": i.fit, "revenueModel": i.revenueModel,
            "potential": i.potential, "effort": i.effort, "hoursPerWeek": n(i.hoursPerWeek),
            "timeToFirstRevenue": i.timeToFirstRevenue, "startupCost": i.startupCost, "anonymity": i.anonymity,
            "firstSteps": i.firstSteps, "risks": i.risks, "status": i.status, "goal": n(i.goal), "agent": i.agent,
            "createdAt": d(i.createdAt),
        ] }
        var root: [String: Any] = [
            "app": "FrogFirst", "version": 1, "exportedAt": J.iso.string(from: now), "source": "macos",
            "settings": settings, "goals": goals, "tasks": tasks, "timelogs": logs, "runs": runs, "ideas": ideas,
        ]
        if let pd = b.projectData { root.merge(projectDict(pd)) { a, _ in a } }
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}
