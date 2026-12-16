import Foundation

// Projects, milestones, prompts and project log entries (backup structs + parsing/export helpers).

public struct BProject: Equatable, Sendable {
    public var id: String, name: String
    public var description = "", folder = "", status = "active", color = "#2563EB", icon = "📁"
    public var notes = "", risk = "internal"
    public var links: [String] = [], attachments: [String] = []
    public var goal: String?
    public var contextSummary = ""
    public var createdAt: Date?
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct BMilestone: Equatable, Sendable {
    public var id: String, project: String, title: String
    public var due: Date?
    public var done = false
    public var order = 0.0
    public init(id: String, project: String, title: String) { self.id = id; self.project = project; self.title = title }
}

public struct BPrompt: Equatable, Sendable {
    public var id: String, project: String?, title: String
    public var request = "", target = "claude-code", prompt = "", agent = "claude", status = "saved"
    public var criteria: [String] = [], assumptions: [String] = [], questions: [String] = []
    public var version = 1
    public var parent: String?
    public var isTemplate = false
    public var createdAt: Date?
    public init(id: String, project: String?, title: String) { self.id = id; self.project = project; self.title = title }
}

public struct BProjectLog: Equatable, Sendable {
    public var id: String, project: String
    public var kind = "note", title = "", body = ""
    public var run: String?
    public var createdAt: Date?
    public init(id: String, project: String) { self.id = id; self.project = project }
}

public struct ProjectData: Sendable {
    public var projects: [BProject] = []
    public var milestones: [BMilestone] = []
    public var prompts: [BPrompt] = []
    public var logs: [BProjectLog] = []
    public init() {}
}

extension Backup {
    static func projectData(_ root: [String: Any]) -> ProjectData? {
        guard root["projects"] is [Any] else { return nil }
        let list = { (k: String) in (root[k] as? [Any] ?? []).compactMap { $0 as? [String: Any] } }
        var out = ProjectData()
        for d in list("projects") {
            guard let name = J.str(d["name"])?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
            var p = BProject(id: docId(d), name: name)
            p.description = J.str(d["description"]) ?? ""; p.folder = J.str(d["folder"]) ?? ""
            p.status = oneOf(d["status"], ["active", "paused", "done", "archived"], "active")
            p.color = J.str(d["color"]).flatMap { $0.hasPrefix("#") ? $0 : nil } ?? "#2563EB"
            p.icon = J.str(d["icon"]) ?? "📁"; p.notes = J.str(d["notes"]) ?? ""
            p.risk = oneOf(d["risk"], ["lab", "internal", "production"], "internal")
            p.links = J.strings(d["links"]); p.attachments = J.strings(d["attachments"])
            p.goal = J.id(d["goal"]); p.contextSummary = J.str(d["contextSummary"]) ?? ""
            p.createdAt = J.date(d["createdAt"])
            out.projects.append(p)
        }
        let ids = Set(out.projects.map(\.id))
        for d in list("milestones") {
            guard let pid = J.id(d["project"]), ids.contains(pid), let t = J.str(d["title"]), !t.isEmpty else { continue }
            var m = BMilestone(id: docId(d), project: pid, title: t)
            m.due = J.date(d["due"]); m.done = J.bool(d["done"]) ?? false; m.order = J.num(d["order"]) ?? 0
            out.milestones.append(m)
        }
        for d in list("prompts") {
            guard let t = J.str(d["title"]), !t.isEmpty else { continue }
            var p = BPrompt(id: docId(d), project: J.id(d["project"]).flatMap { ids.contains($0) ? $0 : nil }, title: t)
            p.request = J.str(d["request"]) ?? ""; p.target = J.str(d["target"]) ?? "claude-code"; p.prompt = J.str(d["prompt"]) ?? ""
            p.agent = J.str(d["agent"]) ?? "claude"; p.status = oneOf(d["status"], ["draft", "saved", "used"], "saved")
            p.criteria = J.strings(d["criteria"]); p.assumptions = J.strings(d["assumptions"]); p.questions = J.strings(d["questions"])
            p.version = J.int(d["version"]) ?? 1; p.parent = J.id(d["parent"]); p.isTemplate = J.bool(d["isTemplate"]) ?? false
            p.createdAt = J.date(d["createdAt"])
            out.prompts.append(p)
        }
        for d in list("projectLogs") {
            guard let pid = J.id(d["project"]), ids.contains(pid) else { continue }
            var l = BProjectLog(id: docId(d), project: pid)
            l.kind = J.str(d["kind"]) ?? "note"; l.title = J.str(d["title"]) ?? ""; l.body = J.str(d["body"]) ?? ""
            l.run = J.id(d["run"]); l.createdAt = J.date(d["createdAt"])
            out.logs.append(l)
        }
        return out
    }

    static func projectDict(_ p: ProjectData) -> [String: Any] {
        let d = J.isoString, n = J.orNull
        return [
            "projects": p.projects.map { x in [
                "_id": x.id, "name": x.name, "description": x.description, "folder": x.folder, "status": x.status, "color": x.color,
                "icon": x.icon, "notes": x.notes, "risk": x.risk, "links": x.links, "attachments": x.attachments, "goal": n(x.goal),
                "contextSummary": x.contextSummary, "createdAt": d(x.createdAt),
            ] as [String: Any] },
            "milestones": p.milestones.map { m in [
                "_id": m.id, "project": m.project, "title": m.title, "due": d(m.due), "done": m.done, "order": m.order,
            ] as [String: Any] },
            "prompts": p.prompts.map { x in [
                "_id": x.id, "project": n(x.project), "title": x.title, "request": x.request, "target": x.target, "prompt": x.prompt,
                "agent": x.agent, "status": x.status, "criteria": x.criteria, "assumptions": x.assumptions, "questions": x.questions,
                "version": x.version, "parent": n(x.parent), "isTemplate": x.isTemplate, "createdAt": d(x.createdAt),
            ] as [String: Any] },
            "projectLogs": p.logs.map { l in [
                "_id": l.id, "project": l.project, "kind": l.kind, "title": l.title, "body": l.body, "run": n(l.run), "createdAt": d(l.createdAt),
            ] as [String: Any] },
        ]
    }
}
