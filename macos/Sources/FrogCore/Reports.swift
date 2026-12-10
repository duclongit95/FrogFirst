import Foundation

// Pure aggregation helpers for weekly reports (port of backend/src/logic/reports.js).

public enum LogKind: String, Codable, CaseIterable, Sendable { case free, focus, pomodoro }

public struct RLog: Sendable {
    public var task: String?
    public var start: Date
    public var end: Date?
    public var kind: LogKind
    public var pomodoroCompleted: Bool
    public var interruptions: Int
    public init(task: String?, start: Date, end: Date?, kind: LogKind = .free, pomodoroCompleted: Bool = false, interruptions: Int = 0) {
        self.task = task; self.start = start; self.end = end; self.kind = kind
        self.pomodoroCompleted = pomodoroCompleted; self.interruptions = interruptions
    }
}

public struct RTask: Sendable {
    public var id: String
    public var status: TaskStatus
    public var parent: String?
    public var top20: Bool
    public var abcde: Abcde?
    public var quadrant: Quadrant?
    public var completedAt: Date?
    public var estimateMin: Double?
    public var frogDate: String?
    public init(id: String, status: TaskStatus, parent: String? = nil, top20: Bool = false, abcde: Abcde? = nil,
                quadrant: Quadrant? = nil, completedAt: Date? = nil, estimateMin: Double? = nil, frogDate: String? = nil) {
        self.id = id; self.status = status; self.parent = parent; self.top20 = top20; self.abcde = abcde
        self.quadrant = quadrant; self.completedAt = completedAt; self.estimateMin = estimateMin; self.frogDate = frogDate
    }
}

public struct DayBar: Equatable, Sendable { public var date: String; public var top20: Int; public var other: Int }

public struct WeekReport: Sendable {
    public var weekStart: String, weekEnd: String
    public var totalMinutes: Int, topMinutes: Int, topPct: Int
    public var frogsEaten: Int, frogsSet: Int
    public var pomodoros: Int, interruptions: Int
    public var doneCount: Int
    public var estimateAccuracy: Int?
    public var estimateSamples: Int
    public var daily: [DayBar]
    public var byAbcde: [String: Int] // A…E, none
    public var byQuadrant: [String: Int] // Q1…Q4, none
}

public struct GoalValue: Equatable, Sendable { public var goal: String?; public var value: Double }

public enum Reports {
    /// Minutes of a time log; open logs count up to `now`. Never negative.
    public static func logMinutes(start: Date, end: Date?, now: Date = Date()) -> Double {
        max(0, (end ?? now).timeIntervalSince(start) / 60)
    }

    public static func week(start weekStart: String, logs: [RLog], tasks: [RTask], now: Date = Date()) -> WeekReport {
        let days = (0..<7).map { Day.addDays(weekStart, $0) }
        let weekEnd = days[6]
        let byId = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // sub-task time is attributed to its top-level parent for top20 / quadrant purposes
        func root(_ t: RTask?) -> RTask? { guard let t, let p = t.parent else { return t }; return byId[p] ?? t }

        var top = Array(repeating: 0.0, count: 7), other = Array(repeating: 0.0, count: 7)
        var byAbcde: [String: Double] = ["A": 0, "B": 0, "C": 0, "D": 0, "E": 0, "none": 0]
        var byQuad: [String: Double] = ["Q1": 0, "Q2": 0, "Q3": 0, "Q4": 0, "none": 0]
        var minutesByTask: [String: Double] = [:]
        var total = 0.0, topMinutes = 0.0, pomodoros = 0, interruptions = 0

        for log in logs {
            guard let di = days.firstIndex(of: Day.ymd(log.start)) else { continue }
            let m = logMinutes(start: log.start, end: log.end, now: now)
            let task = root(log.task.flatMap { byId[$0] })
            total += m
            if task?.top20 == true { top[di] += m; topMinutes += m } else { other[di] += m }
            byAbcde[task?.abcde?.rawValue ?? "none", default: 0] += m
            byQuad[task?.quadrant?.rawValue ?? "none", default: 0] += m
            if let id = log.task { minutesByTask[id, default: 0] += m }
            if log.kind == .pomodoro && log.pomodoroCompleted { pomodoros += 1 }
            interruptions += log.interruptions
        }

        func inWeek(_ d: Date?) -> Bool { guard let d else { return false }; let s = Day.ymd(d); return s >= weekStart && s <= weekEnd }
        let done = tasks.filter { $0.status == .done && inWeek($0.completedAt) }
        let frogs = tasks.filter { ($0.frogDate ?? "") >= weekStart && ($0.frogDate ?? "") <= weekEnd && $0.frogDate != nil }
        var acc: [Double] = []
        for t in done {
            let actual = minutesByTask[t.id] ?? 0
            if let est = t.estimateMin, est > 0, actual > 0 { acc.append(max(0, 1 - abs(actual - est) / est)) }
        }
        func r(_ x: Double) -> Int { Int(x.rounded()) }
        return WeekReport(
            weekStart: weekStart, weekEnd: weekEnd,
            totalMinutes: r(total), topMinutes: r(topMinutes), topPct: total > 0 ? r(topMinutes / total * 100) : 0,
            frogsEaten: frogs.filter { $0.status == .done }.count, frogsSet: frogs.count,
            pomodoros: pomodoros, interruptions: interruptions, doneCount: done.count,
            estimateAccuracy: acc.isEmpty ? nil : r(acc.reduce(0, +) / Double(acc.count) * 100),
            estimateSamples: acc.count,
            daily: days.indices.map { DayBar(date: days[$0], top20: r(top[$0]), other: r(other[$0])) },
            byAbcde: byAbcde.mapValues(r), byQuadrant: byQuad.mapValues(r))
    }

    /// Sum of open top-level task value per goal (nil = no goal), sorted desc.
    public static func valueByGoal(_ tasks: [Annotated]) -> [GoalValue] {
        var map: [String: Double] = [:]
        for t in tasks where t.task.isOpenTopLevel { map[t.task.goal ?? "", default: 0] += t.value }
        return stableSorted(map.map { GoalValue(goal: $0.key.isEmpty ? nil : $0.key, value: roundTo($0.value, 2)) }
            .sorted { ($0.goal ?? "") < ($1.goal ?? "") }) { $0.value > $1.value }
    }
}
