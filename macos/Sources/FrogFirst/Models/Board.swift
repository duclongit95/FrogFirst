import Foundation
import FrogCore

/// A computed snapshot of tasks + goals with priority annotations, built from SwiftData query results.
struct Board {
    let tasks: [TaskItem]
    let goals: [GoalItem]
    let ann: [String: Annotated]
    let byId: [String: TaskItem]
    let goalById: [String: GoalItem]
    let today: String

    init(tasks: [TaskItem], goals: [GoalItem], settings: BSettings, now: Date = Date()) {
        self.tasks = tasks
        self.goals = goals
        let gmap = Dictionary(goals.map { ($0.uid, $0.pgoal) }, uniquingKeysWith: { a, _ in a })
        let list = Priority.annotate(tasks.map(\.ptask), goals: gmap, urgentDays: settings.urgentDays, now: now)
        ann = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        byId = Dictionary(tasks.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        goalById = Dictionary(goals.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        today = Day.ymd(now)
    }

    var annotatedList: [Annotated] { tasks.compactMap { ann[$0.uid] } }

    func a(_ t: TaskItem) -> Annotated? { ann[t.uid] }
    func goal(_ t: TaskItem) -> GoalItem? { t.goalId.flatMap { goalById[$0] } }
    func children(of t: TaskItem) -> [TaskItem] {
        tasks.filter { $0.parentId == t.uid }.sorted { ($0.order, $0.createdAt) < ($1.order, $1.createdAt) }
    }

    /// Open top-level tasks ordered by ABCDE → rank → value.
    var openTop: [TaskItem] { sortAbcde(tasks.filter { $0.parentId == nil && $0.status.isOpen }) }

    func sortAbcde(_ list: [TaskItem]) -> [TaskItem] {
        stableSorted(list) { x, y in
            guard let ax = ann[x.uid], let ay = ann[y.uid] else { return false }
            return Priority.compareAbcde(ax, ay)
        }
    }

    func frog(on date: String) -> TaskItem? {
        tasks.first { $0.parentId == nil && $0.frogDate == date && $0.status != .archived }
    }

    var frogSuggestion: TaskItem? { Priority.suggestFrog(annotatedList).flatMap { byId[$0.id] } }

    func dailyPlanTasks() -> [DailyPlanTask] {
        tasks.compactMap { t in
            guard let a = ann[t.uid] else { return nil }
            return DailyPlanTask(annotated: a, plannedDate: t.plannedDate, frogDate: t.frogDate, estimateMin: t.estimateMin)
        }
    }
}
