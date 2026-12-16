import Foundation
import SwiftData
import FrogCore

// Task / goal / timer operations used by the views.
extension AppStore {
    @discardableResult
    func newTask(title: String, goalId: String? = nil, abcde: Abcde? = nil, plannedDate: String? = nil,
                 parentId: String? = nil, estimateMin: Int? = nil, projectId: String? = nil) -> TaskItem {
        let t = TaskItem(title: title.trimmingCharacters(in: .whitespacesAndNewlines))
        t.projectId = projectId
        t.goalId = goalId
        t.abcde = abcde
        t.plannedDate = plannedDate
        t.parentId = parentId
        t.estimateMin = estimateMin
        if let gid = goalId, let g = all(GoalItem.self).first(where: { $0.uid == gid }) { t.keyArea = g.keyArea }
        if let pid = parentId, let p = task(pid) {
            t.goalId = p.goalId; t.keyArea = p.keyArea; t.abcde = t.abcde ?? p.abcde; t.projectId = p.projectId
            t.order = Double(all(TaskItem.self).filter { $0.parentId == pid }.count)
        }
        context.insert(t)
        touchProject(t.projectId)
        save()
        return t
    }

    func task(_ uid: String) -> TaskItem? {
        try? context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.uid == uid })).first
    }

    func touch(_ t: TaskItem) { t.updatedAt = Date(); touchProject(t.projectId); save() }

    func setDone(_ t: TaskItem, _ done: Bool) {
        if done {
            t.status = .done
            t.completedAt = Date()
            stopTimer(for: t.uid)
            onTaskDone?(t.uid)
        } else {
            t.status = .todo
            t.completedAt = nil
        }
        touch(t)
    }

    func setFrog(_ t: TaskItem, date: String) {
        for other in all(TaskItem.self) where other.frogDate == date && other.uid != t.uid { other.frogDate = nil }
        t.frogDate = date
        if t.plannedDate == nil { t.plannedDate = date }
        if t.abcde == nil { t.abcde = .A }
        touch(t)
    }

    func unsetFrog(_ t: TaskItem) { t.frogDate = nil; touch(t) }

    func archive(_ t: TaskItem) { t.status = .archived; stopTimer(for: t.uid); touch(t) }

    /// Deletes a task with its sub-tasks, time logs and AI runs.
    func deleteTask(_ t: TaskItem) {
        let all = all(TaskItem.self)
        var ids: Set<String> = [t.uid]
        var frontier = [t.uid]
        while let id = frontier.popLast() {
            for c in all where c.parentId == id && !ids.contains(c.uid) { ids.insert(c.uid); frontier.append(c.uid) }
        }
        for x in all where ids.contains(x.uid) { context.delete(x) }
        for l in self.all(TimeLogItem.self) where l.taskId.map(ids.contains) == true { context.delete(l) }
        for r in self.all(AgentRunItem.self) where r.taskId.map(ids.contains) == true { context.delete(r) }
        save()
        revision += 1
    }

    // MARK: goals

    @discardableResult
    func newGoal(title: String) -> GoalItem {
        let g = GoalItem(title: title)
        context.insert(g); save(); return g
    }

    func deleteGoal(_ g: GoalItem) {
        for t in all(TaskItem.self) where t.goalId == g.uid { t.goalId = nil }
        for i in all(IdeaItem.self) where i.goalId == g.uid { i.goalId = nil }
        context.delete(g)
        save()
        revision += 1
    }

    // MARK: manual timer (single handle)

    var runningLog: TimeLogItem? {
        try? context.fetch(FetchDescriptor<TimeLogItem>(predicate: #Predicate { $0.end == nil && $0.kindRaw != "pomodoro" })).first
    }

    func startTimer(task: TaskItem?, kind: LogKind = .free) {
        stopTimer()
        onManualTimerStart?()
        let log = TimeLogItem(taskId: task?.uid, start: Date())
        log.kind = kind
        context.insert(log)
        if let task, task.status == .todo { task.status = .doing; task.updatedAt = Date() }
        save()
        revision += 1
    }

    /// Stops the running manual timer (optionally only when it belongs to `taskId`).
    func stopTimer(for taskId: String? = nil) {
        guard let log = runningLog else { return }
        if let taskId, log.taskId != taskId { return }
        log.end = Date()
        save()
        revision += 1
    }
}
