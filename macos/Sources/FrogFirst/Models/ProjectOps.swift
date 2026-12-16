import Foundation
import SwiftData
import FrogCore

extension AppStore {
    func project(_ uid: String?) -> ProjectItem? {
        guard let uid else { return nil }
        return try? context.fetch(FetchDescriptor<ProjectItem>(predicate: #Predicate { $0.uid == uid })).first
    }

    @discardableResult
    func newProject(name: String, folder: String = "", risk: String = "internal") -> ProjectItem {
        let p = ProjectItem(name: name)
        p.folder = folder; p.risk = risk
        let colors = ["#2563EB", "#3FA34D", "#8B5CF6", "#F59E0B", "#DC2626", "#0EA5E9", "#EC4899"]
        p.color = colors[count(ProjectItem.self) % colors.count]
        context.insert(p)
        save()
        return p
    }

    /// Unlinks tasks and runs, deletes milestones, prompts and the log.
    func deleteProject(_ p: ProjectItem) {
        let id = p.uid
        for t in all(TaskItem.self) where t.projectId == id { t.projectId = nil }
        for r in all(AgentRunItem.self) where r.projectId == id { r.projectId = nil }
        for m in all(MilestoneItem.self) where m.projectId == id { context.delete(m) }
        for x in all(PromptItem.self) where x.projectId == id { context.delete(x) }
        for l in all(ProjectLogItem.self) where l.projectId == id { context.delete(l) }
        context.delete(p)
        save()
        revision += 1
    }

    @discardableResult
    func addLog(_ projectId: String, kind: String, title: String, body: String, runId: String? = nil) -> ProjectLogItem {
        let l = ProjectLogItem(projectId: projectId)
        l.kind = kind; l.title = title; l.body = body; l.runId = runId
        context.insert(l)
        project(projectId)?.lastActivityAt = Date()
        save()
        return l
    }

    func touchProject(_ id: String?) {
        guard let p = project(id) else { return }
        p.lastActivityAt = Date(); p.updatedAt = Date()
    }
}
