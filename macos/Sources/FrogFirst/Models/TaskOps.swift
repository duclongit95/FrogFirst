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

    /// Commits a daily plan atomically: sets `plannedDate` and `frogDate` together for `commit.date`,
    /// overwrites any previous `plannedDate`, clears stale time blocks, and applies carryover moves.
    func commitDailyPlan(_ commit: DailyPlanCommit) {
        let allTasks = all(TaskItem.self)
        let byId = Dictionary(allTasks.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        let now = Date()
        var touchedProjects: Set<String> = []

        func markTouched(_ t: TaskItem) {
            t.updatedAt = now
            if let pid = t.projectId { touchedProjects.insert(pid) }
        }

        func move(_ t: TaskItem, to newDate: String?) {
            if t.plannedDate != newDate {
                t.plannedDate = newDate
                t.blockStart = nil
                t.blockEnd = nil
            }
            if t.frogDate != nil && t.frogDate != commit.date {
                t.frogDate = nil
            }
            markTouched(t)
        }

        // Clear any existing frog on `commit.date` other than the committed frog
        // (preserve an already-done frog if no replacement frog was chosen).
        for t in allTasks where t.frogDate == commit.date && t.uid != commit.frogId && (t.status.isOpen || commit.frogId != nil) {
            t.frogDate = nil
            markTouched(t)
        }

        // Return tasks removed from `commit.date` or explicitly sent to backlog.
        for id in commit.clearSchedule {
            guard let t = byId[id] else { continue }
            t.plannedDate = nil
            t.blockStart = nil
            t.blockEnd = nil
            if t.frogDate == commit.date || t.status.isOpen { t.frogDate = nil }
            markTouched(t)
        }

        // Reschedule carryover tasks moved to another date.
        for (id, target) in commit.rescheduleOther {
            guard let t = byId[id] else { continue }
            if t.plannedDate != target {
                t.plannedDate = target
                t.blockStart = nil
                t.blockEnd = nil
            }
            if t.frogDate != nil && t.status.isOpen { t.frogDate = nil }
            markTouched(t)
        }

        // Schedule frog + main tasks on `commit.date` (overwriting old plannedDate and clearing old time blocks).
        for id in commit.scheduleOnDate {
            guard let t = byId[id] else { continue }
            move(t, to: commit.date)
        }

        // Set the committed frog on `commit.date`.
        if let fid = commit.frogId, let frog = byId[fid] {
            if frog.plannedDate != commit.date {
                frog.plannedDate = commit.date
                frog.blockStart = nil
                frog.blockEnd = nil
            }
            frog.frogDate = commit.date
            if frog.abcde == nil { frog.abcde = .A }
            markTouched(frog)
        }

        for pid in touchedProjects { touchProject(pid) }
        save()
        revision += 1
    }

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
