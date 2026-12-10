import Foundation

// Pure prioritisation logic: Pareto 80/20, Eisenhower matrix, frog suggestion.
// Mirrors backend/src/logic/priority.js of the web version.

public enum Abcde: String, Codable, CaseIterable, Sendable {
    case A, B, C, D, E
    public var index: Int { Abcde.allCases.firstIndex(of: self)! }
}

public enum Quadrant: String, Codable, CaseIterable, Sendable { case Q1, Q2, Q3, Q4 }

public enum TaskStatus: String, Codable, CaseIterable, Sendable {
    case todo, doing, ai_running, review, done, archived
    public var isOpen: Bool { [.todo, .doing, .ai_running, .review].contains(self) }
}

/// The fields priority logic needs from a task.
public struct PTask: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var status: TaskStatus
    public var abcde: Abcde?
    public var abcdeRank: Int?
    public var impact: Double?
    public var effort: Double?
    public var goal: String?
    public var parent: String?
    public var dueDate: Date?
    public var quadrant: Quadrant?

    public init(id: String, title: String = "", status: TaskStatus = .todo, abcde: Abcde? = nil, abcdeRank: Int? = nil,
                impact: Double? = nil, effort: Double? = nil, goal: String? = nil, parent: String? = nil,
                dueDate: Date? = nil, quadrant: Quadrant? = nil) {
        self.id = id; self.title = title; self.status = status; self.abcde = abcde; self.abcdeRank = abcdeRank
        self.impact = impact; self.effort = effort; self.goal = goal; self.parent = parent
        self.dueDate = dueDate; self.quadrant = quadrant
    }

    public var isOpenTopLevel: Bool { status.isOpen && parent == nil }
}

public struct PGoal: Identifiable, Equatable, Sendable {
    public var id: String
    public var priority: Int
    public init(id: String, priority: Int) { self.id = id; self.priority = priority }
}

/// A task with its computed priority fields.
public struct Annotated: Identifiable, Equatable, Sendable {
    public var task: PTask
    public var value: Double
    public var urgent: Bool
    public var important: Bool
    public var suggestedQuadrant: Quadrant
    public var effectiveQuadrant: Quadrant
    public var top20: Bool
    public var id: String { task.id }

    public init(task: PTask, value: Double, urgent: Bool = false, important: Bool = false,
                suggestedQuadrant: Quadrant = .Q4, effectiveQuadrant: Quadrant? = nil, top20: Bool = false) {
        self.task = task; self.value = value; self.urgent = urgent; self.important = important
        self.suggestedQuadrant = suggestedQuadrant; self.effectiveQuadrant = effectiveQuadrant ?? suggestedQuadrant
        self.top20 = top20
    }
}

public struct ParetoPoint: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var value: Double
    public var cumPct: Double
    public var itemPct: Double
    public var top: Bool
}

public enum Priority {
    public static let goalWeights: [Int: Double] = [1: 1.0, 2: 1.25, 3: 1.5]
    public static let noGoalWeight = 0.9
    public static let abcdeWeights: [Abcde: Double] = [.A: 1.5, .B: 1.15, .C: 0.8, .D: 0.6, .E: 0.3]
    public static let unlabelledWeight = 1.0

    public static func goalWeight(_ goal: PGoal?) -> Double {
        guard let goal else { return noGoalWeight }
        return goalWeights[goal.priority] ?? goalWeights[1]!
    }

    public static func abcdeWeight(_ a: Abcde?) -> Double {
        guard let a else { return unlabelledWeight }
        return abcdeWeights[a] ?? unlabelledWeight
    }

    static func clamp(_ v: Double?, _ lo: Double, _ hi: Double, _ fallback: Double) -> Double {
        guard let v, v.isFinite else { return fallback }
        return Swift.min(hi, Swift.max(lo, v))
    }

    /// value = impact / effort × goalWeight × abcdeWeight
    public static func taskValue(_ t: PTask, goal: PGoal?) -> Double {
        let impact = clamp(t.impact, 1, 10, 5)
        let effort = clamp(t.effort, 1, 10, 5)
        return impact / effort * goalWeight(goal) * abcdeWeight(t.abcde)
    }

    /// End of the local day `urgentDays` days after `now`.
    public static func urgentCutoff(now: Date, urgentDays: Int) -> Date {
        let cal = Day.calendar
        let day = cal.date(byAdding: .day, value: urgentDays, to: now)!
        let start = cal.startOfDay(for: day)
        return cal.date(byAdding: DateComponents(day: 1, nanosecond: -1_000_000), to: start)!
    }

    public static func isUrgent(_ t: PTask, now: Date, urgentDays: Int = 2) -> Bool {
        guard let due = t.dueDate else { return false }
        return due <= urgentCutoff(now: now, urgentDays: urgentDays)
    }

    public static func isImportant(_ t: PTask) -> Bool {
        t.abcde == .A || t.abcde == .B || (t.impact ?? 0) >= 7
    }

    /// Suggested Eisenhower quadrant. D/E labels win over urgency/importance.
    public static func suggestQuadrant(_ t: PTask, now: Date, urgentDays: Int = 2) -> Quadrant {
        if t.abcde == .E { return .Q4 }
        if t.abcde == .D { return .Q3 }
        let u = isUrgent(t, now: now, urgentDays: urgentDays)
        let i = isImportant(t)
        if u && i { return .Q1 }
        if i { return .Q2 }
        if u { return .Q3 }
        return .Q4
    }

    /// Vital-few size: ceil(20% × n), min 1 (0 when n = 0).
    public static func topCount(_ n: Int) -> Int {
        n <= 0 ? 0 : Swift.max(1, Int((Double(n) * 0.2).rounded(.up)))
    }

    public static func annotate(_ tasks: [PTask], goals: [String: PGoal], urgentDays: Int = 2, now: Date = Date()) -> [Annotated] {
        var out = tasks.map { t -> Annotated in
            let goal = t.goal.flatMap { goals[$0] }
            let suggested = suggestQuadrant(t, now: now, urgentDays: urgentDays)
            return Annotated(task: t, value: roundTo(taskValue(t, goal: goal), 4),
                             urgent: isUrgent(t, now: now, urgentDays: urgentDays), important: isImportant(t),
                             suggestedQuadrant: suggested, effectiveQuadrant: t.quadrant ?? suggested)
        }
        let topIds = Set(top20(out).map(\.id))
        for i in out.indices { out[i].top20 = topIds.contains(out[i].id) }
        return out
    }

    static func byValueDesc(_ a: Annotated, _ b: Annotated) -> Bool { a.value > b.value }

    /// Vital-few among open top-level tasks, by value desc (stable).
    public static func top20(_ tasks: [Annotated]) -> [Annotated] {
        let pool = stableSorted(tasks.filter { $0.task.isOpenTopLevel }, by: byValueDesc)
        return Array(pool.prefix(topCount(pool.count)))
    }

    /// Frog: open A tasks by abcde → rank → value; fallback highest-value vital-few task.
    public static func suggestFrog(_ tasks: [Annotated]) -> Annotated? {
        let open = tasks.filter { $0.task.isOpenTopLevel }
        let a = open.filter { $0.task.abcde == .A }
        if !a.isEmpty { return stableSorted(a, by: compareAbcde).first }
        return top20(open).first
    }

    /// Ordering: ABCDE letter, then rank (missing last), then value desc.
    public static func compareAbcde(_ a: Annotated, _ b: Annotated) -> Bool {
        let la = a.task.abcde?.index ?? 99, lb = b.task.abcde?.index ?? 99
        if la != lb { return la < lb }
        let ra = a.task.abcdeRank ?? Int.max, rb = b.task.abcdeRank ?? Int.max
        if ra != rb { return ra < rb }
        return a.value > b.value
    }

    /// Cumulative Pareto curve over open top-level tasks.
    public static func paretoCurve(_ tasks: [Annotated]) -> [ParetoPoint] {
        let pool = stableSorted(tasks.filter { $0.task.isOpenTopLevel }, by: byValueDesc)
        let total = pool.reduce(0) { $0 + $1.value }
        let n = topCount(pool.count)
        var cum = 0.0
        return pool.enumerated().map { i, t in
            cum += t.value
            return ParetoPoint(id: t.id, title: t.task.title, value: roundTo(t.value, 4),
                               cumPct: total > 0 ? roundTo(cum / total * 100, 2) : 0,
                               itemPct: roundTo(Double(i + 1) / Double(pool.count) * 100, 2), top: i < n)
        }
    }

    /// Share (%) of total value held by the vital-few group.
    public static func topValueShare(_ tasks: [Annotated]) -> Double {
        let curve = paretoCurve(tasks)
        guard !curve.isEmpty else { return 0 }
        return curve[topCount(curve.count) - 1].cumPct
    }
}

/// Stable sort (Swift's sort is not guaranteed stable; JS's is).
public func stableSorted<T>(_ a: [T], by less: (T, T) -> Bool) -> [T] {
    a.enumerated().sorted { l, r in
        if less(l.element, r.element) { return true }
        if less(r.element, l.element) { return false }
        return l.offset < r.offset
    }.map(\.element)
}
