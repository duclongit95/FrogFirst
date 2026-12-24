import Foundation
import Observation
import SwiftData
import FrogCore

/// AI review & day plan: create / regenerate / cancel / accept, plus the automatic morning plan.
@MainActor @Observable
final class PlanController {
    @ObservationIgnored private let store: AppStore
    @ObservationIgnored private let ai: AIRunner
    @ObservationIgnored private var timer: Timer?

    init(store: AppStore, ai: AIRunner) {
        self.store = store
        self.ai = ai
        // plans cannot still be generating after a restart
        for p in store.all(AIPlanItem.self) where p.status == "generating" {
            p.status = "failed"; p.error = "App was closed while the plan was being generated."; p.finishedAt = Date()
        }
        store.save()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.autoTick() }
        }
    }

    func plans(on date: String) -> [AIPlanItem] {
        (try? store.context.fetch(FetchDescriptor<AIPlanItem>(predicate: #Predicate { $0.date == date },
                                                              sortBy: [SortDescriptor(\.version)]))) ?? []
    }

    // MARK: create

    @discardableResult
    func create(date: String, note: String, agent: AgentId, trigger: String = "manual", basedOn: AIPlanItem? = nil, feedback: String = "") -> AIPlanItem {
        let existing = plans(on: date)
        let plan = AIPlanItem(date: date) // id exists before the AI is called
        plan.version = (existing.map(\.version).max() ?? 0) + 1
        plan.trigger = trigger
        plan.agent = agent.rawValue
        plan.note = note
        plan.feedback = feedback
        plan.basedOn = basedOn?.uid
        plan.status = "generating"
        store.context.insert(plan)

        let (payload, keys, taskMap) = buildContext(date: date, note: note.isEmpty ? (basedOn?.note ?? "") : note)
        var previous: [String: Any]? = nil
        if let bp = basedOn?.plan {
            // previous plan expressed in the keys of this new context
            previous = AIPlanLogic.toKeys(bp, keys: keys)
        }
        plan.prompt = AIPlanLogic.prompt(payload: payload, language: store.settings.language, feedback: feedback, previous: previous)
        plan.keysData = try? JSONEncoder().encode(keys)
        store.save()

        let uid = plan.uid
        let prompt = plan.prompt
        let model = ai.defaultModel(for: agent)
        let workStart = store.settings.workdayStart
        let pomo = store.settings.pomodoroWork
        Task {
            let r = await ai.think(agentId: agent, prompt: prompt, model: model, key: uid)
            guard let p = self.item(uid), p.status == "generating" else { return }
            p.raw = r.output
            p.finishedAt = Date()
            if r.ok {
                do {
                    let raw = try AIPlanLogic.extractJSON(r.output)
                    let dp = AIPlanLogic.normalize(raw, keys: keys, tasks: taskMap, workdayStart: workStart, pomodoroWork: pomo)
                    p.planData = try JSONEncoder().encode(dp)
                    p.status = "ready"
                } catch {
                    p.status = "failed"; p.error = error.localizedDescription
                }
            } else {
                p.status = "failed"; p.error = r.error; p.hint = r.hint
            }
            self.store.save()
            self.store.revision += 1
        }
        return plan
    }

    func regenerate(_ base: AIPlanItem, feedback: String, agent: AgentId) {
        create(date: base.date, note: base.note, agent: agent, trigger: "regenerate", basedOn: base, feedback: feedback)
    }

    func cancel(_ p: AIPlanItem) {
        guard p.status == "generating" else { return }
        p.status = "cancelled"; p.finishedAt = Date()
        store.save()
        ai.cancelThink(p.uid)
    }

    /// Deletes one plan version (cancels it first if it is still running). Tasks already scheduled by an
    /// accepted plan are left as they are. Deleting also stops the automatic morning plan from re-creating today's plan.
    func delete(_ p: AIPlanItem) {
        if p.status == "generating" { ai.cancelThink(p.uid) }
        UserDefaults.standard.set(p.date, forKey: "aiPlanAutoSkipDay")
        store.context.delete(p)
        store.save()
    }

    func item(_ uid: String) -> AIPlanItem? {
        try? store.context.fetch(FetchDescriptor<AIPlanItem>(predicate: #Predicate { $0.uid == uid })).first
    }

    private func buildContext(date: String, note: String) -> ([String: Any], PlanKeys, [String: PlanTaskInput]) {
        let tasks = store.all(TaskItem.self)
        let goals = store.all(GoalItem.self)
        let board = Board(tasks: tasks, goals: goals, settings: store.settings)
        let subCount = Dictionary(grouping: tasks.filter { $0.parentId != nil && $0.status.isOpen }, by: { $0.parentId! }).mapValues(\.count)
        let projectNames = Dictionary(store.all(ProjectItem.self).map { ($0.uid, $0.name) }, uniquingKeysWith: { a, _ in a })
        let inputs: [PlanTaskInput] = tasks.filter { $0.parentId == nil }.map { t in
            let a = board.a(t)
            var input = PlanTaskInput(id: t.uid, title: t.title, goal: t.goalId, abcde: t.abcde, rank: t.abcdeRank, impact: t.impact,
                                 effort: t.effort, value: a?.value ?? 1, top20: a?.top20 ?? false, urgent: a?.urgent ?? false,
                                 due: t.dueDate, quadrant: a?.effectiveQuadrant ?? .Q4, estimateMin: t.estimateMin, status: t.status,
                                 plannedDate: t.plannedDate, consequence: t.consequence, description: t.details,
                                 subtasks: subCount[t.uid] ?? 0, pomodoros: t.pomodoros)
            input.project = t.projectId.flatMap { projectNames[$0] }
            return input
        }
        let goalInputs: [PlanGoalInput] = goals.map { g in
            let mine = tasks.filter { $0.goalId == g.uid && $0.parentId == nil && $0.status != .archived }
            let pct = mine.isEmpty ? nil : Int((Double(mine.filter { $0.status == .done }.count) / Double(mine.count) * 100).rounded())
            return PlanGoalInput(id: g.uid, title: g.title, horizon: g.horizon, priority: g.priority, keyArea: g.keyArea,
                                 deadline: g.deadline, status: g.status, progressPct: pct)
        }
        let weekAgo = Date().addingTimeInterval(-7 * 86400)
        let done = tasks.filter { $0.status == .done && ($0.completedAt ?? .distantPast) > weekAgo }
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
            .map { (title: $0.title, at: $0.completedAt) }
        let yesterday = Day.addDays(date, -1)
        let yf = tasks.first { $0.frogDate == yesterday && $0.parentId == nil }.map { (title: $0.title, eaten: $0.status == .done) }
        let ctx = AIPlanLogic.context(date: date, tasks: inputs, goals: goalInputs, settings: store.settings,
                                      doneRecent: done, yesterdayFrog: yf, note: note)
        return (ctx.payload, ctx.keys, Dictionary(inputs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }))
    }

    // MARK: accept

    /// Applies a plan: schedule (planned date, time block, order, ABCDE), frog, unplanned tasks back to the backlog,
    /// delegate → D/Q3 and eliminate → E/Q4 labels only, ticked new tasks; other versions become superseded.
    func accept(_ p: AIPlanItem, newTaskIndexes: Set<Int>) -> Int {
        guard let plan = p.plan else { return 0 }
        let date = p.date
        let tasks = store.all(TaskItem.self)
        let byId = Dictionary(tasks.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        let scheduled = Set(plan.schedule.map(\.task))
        // tasks planned for that day but not in the plan go back to the backlog
        for t in tasks where t.parentId == nil && t.plannedDate == date && !scheduled.contains(t.uid) && t.status.isOpen {
            t.plannedDate = nil; t.blockStart = nil; t.blockEnd = nil
        }
        for (i, b) in plan.schedule.enumerated() {
            guard let t = byId[b.task] else { continue }
            t.plannedDate = date; t.blockStart = b.start; t.blockEnd = b.end; t.order = Double(i)
            if let a = b.abcde.flatMap(Abcde.init(rawValue:)) { t.abcde = a }
            if let r = b.rank { t.abcdeRank = r }
            t.updatedAt = Date()
        }
        if let f = plan.frog, let t = byId[f.task] { store.setFrog(t, date: date) }
        for d in plan.delegate { if let t = byId[d.task] { t.abcde = .D; t.quadrant = .Q3; t.updatedAt = Date() } }
        for e in plan.eliminate { if let t = byId[e.task] { t.abcde = .E; t.quadrant = .Q4; t.updatedAt = Date() } }
        var created = 0
        for (i, n) in plan.newTasks.enumerated() where newTaskIndexes.contains(i) {
            let t = store.newTask(title: n.title, goalId: n.goal, abcde: Abcde(rawValue: n.abcde), estimateMin: n.estimateMin)
            t.consequence = n.reason
            created += 1
        }
        for other in plans(on: date) where other.uid != p.uid && ["ready", "accepted", "failed"].contains(other.status) {
            other.status = "superseded"
        }
        p.status = "accepted"
        p.acceptedAt = Date()
        store.save()
        store.revision += 1
        return created
    }

    // MARK: automatic morning plan

    private func autoTick() {
        let s = store.settings
        guard s.aiPlanAuto, let at = HM.toMin(s.aiPlanTime), HM.minutesOfDay(Date()) >= at else { return }
        let today = Day.ymd()
        guard plans(on: today).isEmpty,
              let agent = ai.resolveAutoAgent(allowFallback: false),
              UserDefaults.standard.string(forKey: "aiPlanAutoSkipDay") != today else { return }
        create(date: today, note: "", agent: agent, trigger: "auto")
    }
}
