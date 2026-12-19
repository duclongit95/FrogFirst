import Foundation

// Pure daily-plan suggestion logic: deterministic ranking, capacity budgeting,
// carryover detection, 30-minute fallback estimation and weekend-deadline flagging.

/// The fields daily-plan suggestion needs from a task.
public struct DailyPlanTask: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var status: TaskStatus
    public var parent: String?
    public var abcde: Abcde?
    public var abcdeRank: Int?
    public var value: Double
    public var dueDate: Date?
    public var plannedDate: String?
    public var frogDate: String?
    public var estimateMin: Int?

    public init(id: String, title: String = "", status: TaskStatus = .todo, parent: String? = nil,
                abcde: Abcde? = nil, abcdeRank: Int? = nil, value: Double = 1,
                dueDate: Date? = nil, plannedDate: String? = nil, frogDate: String? = nil,
                estimateMin: Int? = nil) {
        self.id = id; self.title = title; self.status = status; self.parent = parent
        self.abcde = abcde; self.abcdeRank = abcdeRank; self.value = value
        self.dueDate = dueDate; self.plannedDate = plannedDate; self.frogDate = frogDate
        self.estimateMin = estimateMin
    }

    public init(annotated: Annotated, plannedDate: String? = nil, frogDate: String? = nil, estimateMin: Int? = nil) {
        self.init(id: annotated.task.id, title: annotated.task.title, status: annotated.task.status,
                  parent: annotated.task.parent, abcde: annotated.task.abcde, abcdeRank: annotated.task.abcdeRank,
                  value: annotated.value, dueDate: annotated.task.dueDate,
                  plannedDate: plannedDate, frogDate: frogDate, estimateMin: estimateMin)
    }

    public var isOpenTopLevel: Bool { status.isOpen && parent == nil }
}

/// Short primary reason attached to every item in a daily plan suggestion.
public enum DailyPlanReason: String, Codable, CaseIterable, Equatable, Sendable {
    case chosenFrog
    case scheduled
    case overdue
    case dueOnDate
    case dueWeekend
    case carryover
    case priorityA
    case priorityB
    case priorityC
    case highValue
    case delegate
    case eliminate

    /// Short human-readable label (Vietnamese by default, matching app locale).
    public func shortLabel(language: String = "vi") -> String {
        let vi = language != "en"
        switch self {
        case .chosenFrog: return vi ? "Ếch đã chọn" : "Chosen frog"
        case .scheduled: return vi ? "Đã xếp cho ngày này" : "Scheduled for this day"
        case .overdue: return vi ? "Quá hạn" : "Overdue"
        case .dueOnDate: return vi ? "Đến hạn" : "Due on this day"
        case .dueWeekend: return vi ? "Hạn cuối tuần" : "Due this weekend"
        case .carryover: return vi ? "Còn sót từ ngày trước" : "Carried over"
        case .priorityA: return vi ? "Ưu tiên A" : "Priority A"
        case .priorityB: return vi ? "Ưu tiên B" : "Priority B"
        case .priorityC: return vi ? "Ưu tiên C" : "Priority C"
        case .highValue: return vi ? "Giá trị cao" : "High value"
        case .delegate: return vi ? "Nhóm D — nên giao việc" : "Group D — delegate"
        case .eliminate: return vi ? "Nhóm E — nên loại bỏ" : "Group E — eliminate"
        }
    }
}

/// A task annotated for daily-plan display and budgeting.
public struct DailyPlanItem: Identifiable, Equatable, Sendable {
    public var task: DailyPlanTask
    public var id: String { task.id }
    /// Effective estimate in minutes (falls back to `DailyPlan.defaultEstimateMin` = 30 when missing or <= 0).
    public var estimatedMin: Int
    /// True when `estimatedMin` used the 30-minute fallback.
    public var usedDefaultEstimate: Bool
    /// Short primary reason for this item's placement/ranking.
    public var reason: DailyPlanReason
    /// True when `task.dueDate` falls on a Saturday or Sunday.
    public var dueOnWeekend: Bool
    /// True when the task was planned for an earlier day (`< date`) and not rescheduled for `date`.
    public var isCarryover: Bool
    /// True when an eligible task could not fit inside the remaining capacity.
    public var overCapacity: Bool

    public var reasonText: String { reason.shortLabel() }

    public init(task: DailyPlanTask, estimatedMin: Int, usedDefaultEstimate: Bool, reason: DailyPlanReason,
                dueOnWeekend: Bool, isCarryover: Bool, overCapacity: Bool = false) {
        self.task = task; self.estimatedMin = estimatedMin; self.usedDefaultEstimate = usedDefaultEstimate
        self.reason = reason; self.dueOnWeekend = dueOnWeekend; self.isCarryover = isCarryover
        self.overCapacity = overCapacity
    }
}

/// Result of suggesting a plan for a target day within a time capacity.
public struct DailyPlanSuggestion: Equatable, Sendable {
    public var date: String
    public var capacityMin: Int
    /// Suggested (or already-chosen) frog for `date`.
    public var frog: DailyPlanItem?
    /// Main tasks suggested alongside `frog`, fitting within `capacityMin`.
    public var main: [DailyPlanItem]
    /// Open tasks carried over from an earlier planned/frog date (`< date`), in priority order.
    public var carryover: [DailyPlanItem]
    /// Open tasks not included in `frog` or `main` (capacity overflow, D/E tasks, unpicked backlog).
    public var remaining: [DailyPlanItem]
    /// Total estimated minutes of `frog` + `main` (using the 30-minute fallback where missing).
    public var plannedMinutes: Int
    /// True when `plannedMinutes > capacityMin` (for example, when even the frog exceeds capacity).
    public var isOverCapacity: Bool
    /// True when at least one eligible task overflowed `capacityMin` into `remaining`.
    public var hasOverflow: Bool
}

public enum DailyPlan {
    public static let defaultEstimateMin = 30
    public static let defaultCapacityMin = 360

    /// Effective task duration in minutes; falls back to 30 when nil or non-positive.
    public static func effectiveEstimate(_ estimateMin: Int?) -> (minutes: Int, isDefault: Bool) {
        if let e = estimateMin, e > 0 { return (e, false) }
        return (defaultEstimateMin, true)
    }

    /// Pure daily plan suggestion for `date` (YYYY-MM-DD) within `capacityMin` minutes.
    /// Ordering: scheduled for `date` -> due/overdue (including upcoming weekend on Friday)
    /// -> carryover from earlier days -> ABCDE -> rank -> value desc. D/E tasks are never auto-suggested.
    public static func suggest(tasks: [DailyPlanTask], date: String, capacityMin: Int = defaultCapacityMin) -> DailyPlanSuggestion {
        let cap = Swift.max(0, capacityMin)
        let dueCutoff: String = (Day.isYmd(date) && !Day.isWeekend(date))
            ? Day.addDays(Day.nextWorkday(date), -1)
            : date

        struct Candidate {
            let task: DailyPlanTask
            let estimatedMin: Int
            let usedDefaultEstimate: Bool
            let dueOnWeekend: Bool
            let isExplicitFrog: Bool
            let isScheduled: Bool
            let isCarryover: Bool
            let eligibleForPlan: Bool
            let eligibleForFrog: Bool
            let tier: Int
            let subTier: Int
            let reason: DailyPlanReason

            func item(overCapacity: Bool) -> DailyPlanItem {
                DailyPlanItem(task: task, estimatedMin: estimatedMin, usedDefaultEstimate: usedDefaultEstimate,
                              reason: reason, dueOnWeekend: dueOnWeekend, isCarryover: isCarryover,
                              overCapacity: overCapacity)
            }
        }

        let candidates: [Candidate] = tasks.filter(\.isOpenTopLevel).map { t in
            let planned = t.plannedDate.flatMap { Day.isYmd($0) ? $0 : nil }
            let frogDay = t.frogDate.flatMap { Day.isYmd($0) ? $0 : nil }
            let dueDay = t.dueDate.map { Day.ymd($0) }
            let dueOnWeekend = t.dueDate.map { Day.isWeekend($0) } ?? false

            let isExplicitFrog = (frogDay == date)
            let isScheduled = (planned == date || frogDay == date)
            let isOverdue = dueDay.map { $0 < date } ?? false
            let isDueOnDate = dueDay.map { $0 == date } ?? false
            let isDueWeekend = dueDay.map { $0 > date && $0 <= dueCutoff } ?? false
            let isDueOrOverdue = isOverdue || isDueOnDate || isDueWeekend
            let isCarryover = !isScheduled && ((planned.map { $0 < date } ?? false) || (frogDay.map { $0 < date } ?? false))

            let isDE = (t.abcde == .D || t.abcde == .E)
            let eligibleForPlan = !isDE || isScheduled
            let eligibleForFrog = !isDE || isExplicitFrog

            let (estMin, usedDefault) = effectiveEstimate(t.estimateMin)

            let tier: Int
            let subTier: Int
            if isScheduled {
                tier = 0
                subTier = isExplicitFrog ? 0 : 1
            } else if isDueOrOverdue {
                tier = 1
                subTier = isOverdue ? 0 : (isDueOnDate ? 1 : 2)
            } else if isCarryover {
                tier = 2
                subTier = 0
            } else {
                tier = 3
                subTier = 0
            }

            let reason: DailyPlanReason
            if isExplicitFrog { reason = .chosenFrog }
            else if isScheduled { reason = .scheduled }
            else if isDE { reason = t.abcde == .D ? .delegate : .eliminate }
            else if isOverdue { reason = .overdue }
            else if isDueOnDate { reason = .dueOnDate }
            else if isDueWeekend { reason = .dueWeekend }
            else if isCarryover { reason = .carryover }
            else {
                switch t.abcde {
                case .A: reason = .priorityA
                case .B: reason = .priorityB
                case .C: reason = .priorityC
                case .D: reason = .delegate
                case .E: reason = .eliminate
                case nil: reason = .highValue
                }
            }

            return Candidate(task: t, estimatedMin: estMin, usedDefaultEstimate: usedDefault,
                             dueOnWeekend: dueOnWeekend, isExplicitFrog: isExplicitFrog, isScheduled: isScheduled,
                             isCarryover: isCarryover, eligibleForPlan: eligibleForPlan,
                             eligibleForFrog: eligibleForFrog, tier: tier, subTier: subTier, reason: reason)
        }

        func compare(_ a: Candidate, _ b: Candidate) -> Bool {
            if a.tier != b.tier { return a.tier < b.tier }
            if a.subTier != b.subTier { return a.subTier < b.subTier }
            let la = a.task.abcde?.index ?? 99, lb = b.task.abcde?.index ?? 99
            if la != lb { return la < lb }
            let ra = a.task.abcdeRank ?? Int.max, rb = b.task.abcdeRank ?? Int.max
            if ra != rb { return ra < rb }
            return a.task.value > b.task.value
        }

        let eligible = stableSorted(candidates.filter(\.eligibleForPlan), by: compare)
        let excludedDE = stableSorted(candidates.filter { !$0.eligibleForPlan }, by: compare)

        var frog: DailyPlanItem? = nil
        var main: [DailyPlanItem] = []
        var overflow: [DailyPlanItem] = []
        var used = 0

        if cap == 0 {
            overflow = eligible.map { $0.item(overCapacity: true) }
        } else {
            let frogIndex = eligible.firstIndex(where: \.eligibleForFrog)
            if let frogIndex {
                let f = eligible[frogIndex]
                frog = f.item(overCapacity: false)
                used = f.estimatedMin
            }
            for (idx, c) in eligible.enumerated() where idx != frogIndex {
                if used + c.estimatedMin <= cap {
                    main.append(c.item(overCapacity: false))
                    used += c.estimatedMin
                } else {
                    overflow.append(c.item(overCapacity: true))
                }
            }
        }

        let remaining = overflow + excludedDE.map { $0.item(overCapacity: false) }
        let overflowIds = Set(overflow.map(\.id))
        let carryover = stableSorted(candidates.filter(\.isCarryover), by: compare).map {
            $0.item(overCapacity: overflowIds.contains($0.task.id))
        }

        let plannedMinutes = (frog?.estimatedMin ?? 0) + main.reduce(0) { $0 + $1.estimatedMin }
        return DailyPlanSuggestion(
            date: date,
            capacityMin: cap,
            frog: frog,
            main: main,
            carryover: carryover,
            remaining: remaining,
            plannedMinutes: plannedMinutes,
            isOverCapacity: plannedMinutes > cap,
            hasOverflow: !overflow.isEmpty
        )
    }

    /// Default planning day (YYYY-MM-DD): today before 15:00, next workday (Mon–Fri) at/after 15:00.
    public static func defaultPlanYmd(now: Date = Date()) -> String {
        let today = Day.ymd(now)
        return HM.minutesOfDay(now) >= 15 * 60 ? Day.nextWorkday(today) : today
    }

    /// Default planning day as a local-midnight `Date`.
    public static func defaultPlanDate(now: Date = Date()) -> Date {
        Day.parse(defaultPlanYmd(now: now)) ?? now
    }

    /// Open top-level tasks due on the upcoming Saturday/Sunday that should trigger a warning:
    /// active on Friday afternoon (`>= 12:00`, including when closing the day for Monday)
    /// or whenever `targetDate` itself is a Friday.
    public static func fridayWeekendWarnings(tasks: [DailyPlanTask], targetDate: String, now: Date = Date()) -> [DailyPlanTask] {
        let today = Day.ymd(now)
        let refFriday: String
        if Day.isFriday(now) && HM.minutesOfDay(now) >= 12 * 60 {
            refFriday = today
        } else if Day.isFriday(targetDate) {
            refFriday = targetDate
        } else {
            return []
        }
        let sat = Day.addDays(refFriday, 1)
        let sun = Day.addDays(refFriday, 2)
        let matching = tasks.filter { t in
            guard t.isOpenTopLevel, let due = t.dueDate else { return false }
            let d = Day.ymd(due)
            return d == sat || d == sun
        }
        return stableSorted(matching) { a, b in
            let da = a.dueDate.map { Day.ymd($0) } ?? ""
            let db = b.dueDate.map { Day.ymd($0) } ?? ""
            if da != db { return da < db }
            let la = a.abcde?.index ?? 99, lb = b.abcde?.index ?? 99
            if la != lb { return la < lb }
            let ra = a.abcdeRank ?? Int.max, rb = b.abcdeRank ?? Int.max
            if ra != rb { return ra < rb }
            return a.value > b.value
        }
    }

    /// Computes the Today screen snapshot for `today` (YYYY-MM-DD), classifying into one of four modes:
    /// `.committed`, `.unplanned` (previous workday forgot to commit), `.allDone`, or `.weekend`.
    public static func todaySnapshot(tasks: [DailyPlanTask], today: String, capacityMin: Int = defaultCapacityMin) -> TodaySnapshot {
        let top = tasks.filter { $0.parent == nil && $0.status != .archived }
        let openTop = sortByPriority(top.filter { $0.status.isOpen })
        let nextWork = Day.nextWorkday(today)

        if Day.isWeekend(today) {
            let monOpen = openTop.filter { $0.plannedDate == nextWork || $0.frogDate == nextWork }
            let monFrog = monOpen.first { $0.frogDate == nextWork }
            let monMain = sortByPriority(monOpen.filter { $0.id != monFrog?.id })
            let monIds = Set(monOpen.map(\.id))
            let monMin = monOpen.reduce(0) { $0 + effectiveEstimate($1.estimateMin).minutes }
            let other = openTop.filter { !monIds.contains($0.id) }
            return TodaySnapshot(
                today: today,
                mode: .weekend,
                nextWorkday: nextWork,
                frog: nil,
                committedOpen: [],
                committedDone: [],
                suggestion: nil,
                mondayFrog: monFrog,
                mondayMain: monMain,
                otherOpen: other,
                remainingMinutes: 0,
                mondayMinutes: monMin,
                noOpenTasksAtAll: openTop.isEmpty
            )
        }

        let plannedToday = top.filter { $0.plannedDate == today || $0.frogDate == today }
        let plannedOpen = sortByPriority(plannedToday.filter { $0.status.isOpen })
        let plannedDone = sortByPriority(plannedToday.filter { $0.status == .done })
        let frog = plannedOpen.first { $0.frogDate == today }
            ?? plannedToday.first { $0.frogDate == today }

        if !plannedOpen.isEmpty {
            let committedOpen = plannedOpen.filter { $0.id != frog?.id }
            let committedIds = Set(plannedOpen.map(\.id))
            let other = openTop.filter { !committedIds.contains($0.id) }
            let remMin = plannedOpen.reduce(0) { $0 + effectiveEstimate($1.estimateMin).minutes }
            return TodaySnapshot(
                today: today,
                mode: .committed,
                nextWorkday: nextWork,
                frog: frog,
                committedOpen: committedOpen,
                committedDone: plannedDone,
                suggestion: nil,
                mondayFrog: nil,
                mondayMain: [],
                otherOpen: other,
                remainingMinutes: remMin,
                mondayMinutes: 0,
                noOpenTasksAtAll: false
            )
        }

        if !plannedDone.isEmpty || openTop.isEmpty {
            return TodaySnapshot(
                today: today,
                mode: .allDone,
                nextWorkday: nextWork,
                frog: frog,
                committedOpen: [],
                committedDone: plannedDone,
                suggestion: nil,
                mondayFrog: nil,
                mondayMain: [],
                otherOpen: openTop,
                remainingMinutes: 0,
                mondayMinutes: 0,
                noOpenTasksAtAll: openTop.isEmpty
            )
        }

        let suggestion = suggest(tasks: top, date: today, capacityMin: capacityMin)
        var suggestedIds = Set(suggestion.main.map(\.id))
        if let f = suggestion.frog { suggestedIds.insert(f.id) }
        let other = openTop.filter { !suggestedIds.contains($0.id) }
        return TodaySnapshot(
            today: today,
            mode: .unplanned,
            nextWorkday: nextWork,
            frog: nil,
            committedOpen: [],
            committedDone: [],
            suggestion: suggestion,
            mondayFrog: nil,
            mondayMain: [],
            otherOpen: other,
            remainingMinutes: suggestion.plannedMinutes,
            mondayMinutes: 0,
            noOpenTasksAtAll: false
        )
    }

    private static func sortByPriority(_ list: [DailyPlanTask]) -> [DailyPlanTask] {
        stableSorted(list) { a, b in
            let la = a.abcde?.index ?? 99, lb = b.abcde?.index ?? 99
            if la != lb { return la < lb }
            let ra = a.abcdeRank ?? Int.max, rb = b.abcdeRank ?? Int.max
            if ra != rb { return ra < rb }
            return a.value > b.value
        }
    }
}

/// The four display states of the Today screen.
public enum TodayMode: String, Equatable, Sendable {
    case committed
    case unplanned
    case allDone
    case weekend
}

/// Pure snapshot driving the Today view across committed, unplanned, all-done and weekend states.
public struct TodaySnapshot: Equatable, Sendable {
    public var today: String
    public var mode: TodayMode
    public var nextWorkday: String
    public var frog: DailyPlanTask?
    public var committedOpen: [DailyPlanTask]
    public var committedDone: [DailyPlanTask]
    public var suggestion: DailyPlanSuggestion?
    public var mondayFrog: DailyPlanTask?
    public var mondayMain: [DailyPlanTask]
    public var otherOpen: [DailyPlanTask]
    public var remainingMinutes: Int
    public var mondayMinutes: Int
    public var noOpenTasksAtAll: Bool
}

/// User's chosen disposition for an unfinished carryover task.
public enum CarryoverChoice: Equatable, Sendable {
    case nextWorkday
    case otherDate(String)
    case backlog
}

/// Concrete set of task schedule updates produced when the user commits a daily plan.
public struct DailyPlanCommit: Equatable, Sendable {
    public var date: String
    /// Task id to mark as frog on `date` (also present in `scheduleOnDate`). Nil clears any frog on `date`.
    public var frogId: String?
    /// Open task ids whose `plannedDate` should be set to `date` (overwriting old date and clearing old time block).
    public var scheduleOnDate: [String]
    /// Carryover task ids moved to another specific date (`taskId -> YYYY-MM-DD`).
    public var rescheduleOther: [String: String]
    /// Open task ids whose `plannedDate` should be cleared to `nil` (sent to backlog or removed from `date`).
    public var clearSchedule: [String]

    public var isEmpty: Bool {
        frogId == nil && scheduleOnDate.isEmpty && rescheduleOther.isEmpty && clearSchedule.isEmpty
    }
}

/// Pure editable draft state for the close-of-day planning UI, seeded from a `DailyPlanSuggestion`.
public struct DailyPlanDraft: Equatable, Sendable {
    public var date: String
    public var nextWorkday: String
    public var capacityMin: Int
    public var frogId: String?
    public var mainIds: [String]
    public var carryoverIds: Set<String>
    public var carryoverChoices: [String: CarryoverChoice]
    public var isEdited: Bool

    public init(date: String, nextWorkday: String, capacityMin: Int, frogId: String?, mainIds: [String],
                carryoverIds: Set<String> = [], carryoverChoices: [String: CarryoverChoice] = [:],
                isEdited: Bool = false) {
        self.date = date
        self.nextWorkday = nextWorkday
        self.capacityMin = capacityMin
        self.frogId = frogId
        self.mainIds = mainIds
        self.carryoverIds = carryoverIds
        self.carryoverChoices = carryoverChoices
        self.isEdited = isEdited
    }

    public static func from(suggestion: DailyPlanSuggestion, nextWorkday: String) -> DailyPlanDraft {
        let frogId = suggestion.frog?.id
        let mainIds = suggestion.main.map(\.id)
        let carryoverIds = Set(suggestion.carryover.map(\.id))
        var choices: [String: CarryoverChoice] = [:]
        if suggestion.date == nextWorkday {
            var inPlan = Set(mainIds)
            if let frogId { inPlan.insert(frogId) }
            for id in carryoverIds where inPlan.contains(id) {
                choices[id] = .nextWorkday
            }
        }
        return DailyPlanDraft(
            date: suggestion.date,
            nextWorkday: nextWorkday,
            capacityMin: suggestion.capacityMin,
            frogId: frogId,
            mainIds: mainIds,
            carryoverIds: carryoverIds,
            carryoverChoices: choices,
            isEdited: false
        )
    }

    public var plannedIds: [String] {
        var out: [String] = []
        if let f = frogId { out.append(f) }
        for id in mainIds where id != frogId && !out.contains(id) { out.append(id) }
        return out
    }

    public func isInPlan(_ id: String) -> Bool {
        frogId == id || mainIds.contains(id)
    }

    public func plannedMinutes(estimatesById: [String: Int]) -> Int {
        plannedIds.reduce(0) { $0 + (estimatesById[$1] ?? DailyPlan.defaultEstimateMin) }
    }

    public func isOverCapacity(estimatesById: [String: Int]) -> Bool {
        plannedMinutes(estimatesById: estimatesById) > capacityMin
    }

    public mutating func setCarryover(_ id: String, choice: CarryoverChoice) {
        carryoverChoices[id] = choice
        isEdited = true
        let dest: String?
        switch choice {
        case .nextWorkday: dest = nextWorkday
        case .otherDate(let d): dest = d
        case .backlog: dest = nil
        }
        if dest == date {
            if !isInPlan(id) { mainIds.append(id) }
        } else {
            if frogId == id { frogId = nil }
            mainIds.removeAll { $0 == id }
        }
    }

    public mutating func swapFrog(to newId: String) {
        if newId == frogId { return }
        if let old = frogId, !mainIds.contains(old) {
            mainIds.insert(old, at: 0)
        }
        mainIds.removeAll { $0 == newId }
        frogId = newId
        syncIncludedCarryover(newId)
        isEdited = true
    }

    public mutating func swapMain(_ oldId: String, with newId: String) {
        guard oldId != newId, let idx = mainIds.firstIndex(of: oldId) else { return }
        if frogId == newId { frogId = nil }
        mainIds.removeAll { $0 == newId }
        let targetIdx = min(idx, mainIds.count)
        if targetIdx < mainIds.count, mainIds[targetIdx] == oldId {
            mainIds[targetIdx] = newId
        } else if let currentIdx = mainIds.firstIndex(of: oldId) {
            mainIds[currentIdx] = newId
        } else {
            mainIds.append(newId)
        }
        syncRemovedCarryover(oldId)
        syncIncludedCarryover(newId)
        isEdited = true
    }

    public mutating func addToPlan(_ id: String) {
        guard !isInPlan(id) else { return }
        mainIds.append(id)
        syncIncludedCarryover(id)
        isEdited = true
    }

    public mutating func removeFromPlan(_ id: String) {
        var changed = false
        if frogId == id { frogId = nil; changed = true }
        let before = mainIds.count
        mainIds.removeAll { $0 == id }
        if mainIds.count != before { changed = true }
        if changed {
            syncRemovedCarryover(id)
            isEdited = true
        }
    }

    public mutating func reconcile(validOpenIds: Set<String>, carryoverIds newCarryoverIds: Set<String>) {
        if let f = frogId, !validOpenIds.contains(f) { frogId = nil }
        mainIds.removeAll { !validOpenIds.contains($0) || $0 == frogId }
        carryoverIds = newCarryoverIds
        for id in Array(carryoverChoices.keys) where !validOpenIds.contains(id) {
            carryoverChoices.removeValue(forKey: id)
        }
    }

    public func commitChanges(existingTasks: [DailyPlanTask]) -> DailyPlanCommit {
        let validIds = Set(existingTasks.filter(\.isOpenTopLevel).map(\.id))
        let frog = frogId.flatMap { validIds.contains($0) ? $0 : nil }
        var schedule: [String] = []
        if let frog { schedule.append(frog) }
        for id in mainIds where validIds.contains(id) && id != frog && !schedule.contains(id) {
            schedule.append(id)
        }
        var planSet = Set(schedule)
        var rescheduleOther: [String: String] = [:]
        var clearSet: Set<String> = []

        for (id, choice) in carryoverChoices where validIds.contains(id) {
            switch choice {
            case .nextWorkday:
                if nextWorkday == date {
                    if !planSet.contains(id) { schedule.append(id); planSet.insert(id) }
                } else {
                    schedule.removeAll { $0 == id }
                    planSet.remove(id)
                    rescheduleOther[id] = nextWorkday
                }
            case .otherDate(let d):
                guard Day.isYmd(d) else { continue }
                if d == date {
                    if !planSet.contains(id) { schedule.append(id); planSet.insert(id) }
                } else {
                    schedule.removeAll { $0 == id }
                    planSet.remove(id)
                    rescheduleOther[id] = d
                }
            case .backlog:
                schedule.removeAll { $0 == id }
                planSet.remove(id)
                clearSet.insert(id)
            }
        }

        // Open tasks previously scheduled on `date` that were removed from this plan return to backlog.
        for t in existingTasks where t.isOpenTopLevel {
            let wasOnDate = (t.plannedDate == date || t.frogDate == date)
            if wasOnDate && !planSet.contains(t.id) && rescheduleOther[t.id] == nil {
                clearSet.insert(t.id)
            }
        }

        let finalFrog = frog.flatMap { planSet.contains($0) ? $0 : nil }
        return DailyPlanCommit(
            date: date,
            frogId: finalFrog,
            scheduleOnDate: schedule,
            rescheduleOther: rescheduleOther,
            clearSchedule: Array(clearSet).sorted()
        )
    }

    private mutating func syncIncludedCarryover(_ id: String) {
        guard carryoverIds.contains(id) else { return }
        if date == nextWorkday {
            carryoverChoices[id] = .nextWorkday
        } else {
            carryoverChoices[id] = .otherDate(date)
        }
    }

    private mutating func syncRemovedCarryover(_ id: String) {
        guard carryoverIds.contains(id) else { return }
        if case .nextWorkday = carryoverChoices[id], date == nextWorkday {
            carryoverChoices.removeValue(forKey: id)
        } else if case .otherDate(let d) = carryoverChoices[id], d == date {
            carryoverChoices.removeValue(forKey: id)
        }
    }
}
