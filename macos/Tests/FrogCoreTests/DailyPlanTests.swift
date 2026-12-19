import Foundation
import Testing
@testable import FrogCore

@Test func nextWorkdayThursdayFridayWeekendAndYearBoundary() {
    // Mon–Thu -> next day
    #expect(Day.nextWorkday("2026-12-14") == "2026-12-15") // Mon -> Tue
    #expect(Day.nextWorkday("2026-12-17") == "2026-12-18") // Thu -> Fri

    // Fri, Sat, Sun -> Monday
    #expect(Day.nextWorkday("2026-12-18") == "2026-12-21") // Fri -> Mon
    #expect(Day.nextWorkday("2026-12-19") == "2026-12-21") // Sat -> Mon
    #expect(Day.nextWorkday("2026-12-20") == "2026-12-21") // Sun -> Mon
    #expect(Day.nextWorkday("2026-12-21") == "2026-12-22") // Mon -> Tue

    // Year boundaries (weekday & weekend crossings)
    #expect(Day.nextWorkday("2026-12-31") == "2027-01-01") // Thu -> Fri
    #expect(Day.nextWorkday("2027-01-01") == "2027-01-04") // Fri -> Mon
    #expect(Day.nextWorkday("2027-12-31") == "2028-01-03") // Fri -> Mon across new year
    #expect(Day.nextWorkday("2028-12-29") == "2029-01-01") // Fri -> Mon Jan 1
    #expect(Day.nextWorkday("2028-12-30") == "2029-01-01") // Sat -> Mon Jan 1
    #expect(Day.nextWorkday("2028-12-31") == "2029-01-01") // Sun -> Mon Jan 1

    // Date overload & weekend checks
    #expect(Day.ymd(Day.nextWorkday(local(2026, 12, 18, 17, 30))) == "2026-12-21")
    #expect(!Day.isWeekend("2026-12-17")) // Thu
    #expect(!Day.isWeekend("2026-12-18")) // Fri
    #expect(Day.isWeekend("2026-12-19"))  // Sat
    #expect(Day.isWeekend("2026-12-20"))  // Sun
    #expect(Day.isWeekend(local(2026, 12, 19, 9, 0)))
    #expect(!Day.isWeekend(local(2026, 12, 21, 9, 0)))
    #expect(Day.nextWorkday("invalid") == "invalid")
    #expect(!Day.isWeekend("invalid"))
}

@Test func emptyListAndNonOpenTasksReturnEmptyPlan() {
    let empty = DailyPlan.suggest(tasks: [], date: "2026-12-17", capacityMin: 360)
    #expect(empty.frog == nil)
    #expect(empty.main.isEmpty)
    #expect(empty.carryover.isEmpty)
    #expect(empty.remaining.isEmpty)
    #expect(empty.plannedMinutes == 0)
    #expect(!empty.isOverCapacity)
    #expect(!empty.hasOverflow)

    let closedOnly = DailyPlan.suggest(tasks: [
        DailyPlanTask(id: "done", status: .done, abcde: .A, plannedDate: "2026-12-17"),
        DailyPlanTask(id: "arch", status: .archived, abcde: .A, dueDate: local(2026, 12, 16)),
        DailyPlanTask(id: "sub", status: .todo, parent: "p1", abcde: .A),
    ], date: "2026-12-17", capacityMin: 360)
    #expect(closedOnly.frog == nil)
    #expect(closedOnly.main.isEmpty)
    #expect(closedOnly.carryover.isEmpty)
    #expect(closedOnly.remaining.isEmpty)
}

@Test func noDatesSortsByAbcdeRankValueUses30MinFallbackAndExcludesDE() {
    let tasks = [
        DailyPlanTask(id: "e", abcde: .E, value: 99, estimateMin: 15),
        DailyPlanTask(id: "d", abcde: .D, value: 88, estimateMin: 20),
        DailyPlanTask(id: "none", abcde: nil, value: 12, estimateMin: 0), // 0 -> fallback 30
        DailyPlanTask(id: "c", abcde: .C, value: 5, estimateMin: nil),    // nil -> fallback 30
        DailyPlanTask(id: "b1", abcde: .B, value: 2, estimateMin: 45),
        DailyPlanTask(id: "b2", abcde: .B, value: 6, estimateMin: 30),
        DailyPlanTask(id: "a2", abcde: .A, abcdeRank: 2, value: 10, estimateMin: 60),
        DailyPlanTask(id: "a1", abcde: .A, abcdeRank: 1, value: 1, estimateMin: nil),
    ]
    let plan = DailyPlan.suggest(tasks: tasks, date: "2026-12-17", capacityMin: 360)

    #expect(plan.frog?.id == "a1")
    #expect(plan.frog?.estimatedMin == 30)
    #expect(plan.frog?.usedDefaultEstimate == true)
    #expect(plan.frog?.reason == .priorityA)
    #expect(!plan.frog!.reason.shortLabel(language: "vi").isEmpty)
    #expect(!plan.frog!.reason.shortLabel(language: "en").isEmpty)

    #expect(plan.main.map(\.id) == ["a2", "b2", "b1", "c", "none"])
    #expect(plan.main.map(\.reason) == [.priorityA, .priorityB, .priorityB, .priorityC, .highValue])
    #expect(plan.main.first { $0.id == "none" }?.estimatedMin == 30)
    #expect(plan.main.first { $0.id == "none" }?.usedDefaultEstimate == true)
    #expect(plan.main.first { $0.id == "a2" }?.usedDefaultEstimate == false)

    #expect(plan.carryover.isEmpty)
    #expect(plan.remaining.map(\.id) == ["d", "e"])
    #expect(plan.remaining.map(\.reason) == [.delegate, .eliminate])
    #expect(plan.plannedMinutes == 30 + 60 + 30 + 45 + 30 + 30)
    #expect(!plan.isOverCapacity)
    #expect(!plan.hasOverflow)
}

@Test func thursdayAndFullPriorityOrderWithCarryoverAndReasons() {
    let date = "2026-12-17" // Thursday
    let tasks = [
        DailyPlanTask(id: "backlogA", abcde: .A, value: 10, estimateMin: 30),
        DailyPlanTask(id: "carryB", abcde: .B, value: 3, plannedDate: "2026-12-16", estimateMin: 30),
        DailyPlanTask(id: "carryD", abcde: .D, value: 10, plannedDate: "2026-12-15", estimateMin: 30),
        DailyPlanTask(id: "dueToday", abcde: .C, value: 1, dueDate: local(2026, 12, 17, 17), estimateMin: 30),
        DailyPlanTask(id: "overdue", abcde: .C, value: 1, dueDate: local(2026, 12, 15, 17), estimateMin: 30),
        DailyPlanTask(id: "schedC", abcde: .C, value: 1, plannedDate: date, estimateMin: 30),
        DailyPlanTask(id: "chosenFrog", abcde: .B, value: 1, frogDate: date, estimateMin: 30),
        DailyPlanTask(id: "badDate", abcde: .C, value: 0.5, plannedDate: "", estimateMin: 30),
    ]
    let plan = DailyPlan.suggest(tasks: tasks, date: date, capacityMin: 360)

    #expect(plan.frog?.id == "chosenFrog")
    #expect(plan.frog?.reason == .chosenFrog)
    #expect(plan.main.map(\.id) == ["schedC", "overdue", "dueToday", "carryB", "backlogA", "badDate"])
    #expect(plan.main.map(\.reason) == [.scheduled, .overdue, .dueOnDate, .carryover, .priorityA, .priorityC])
    #expect(plan.carryover.map(\.id) == ["carryB", "carryD"])
    #expect(plan.remaining.map(\.id) == ["carryD"])
    #expect(plan.remaining.first?.isCarryover == true)
    #expect(plan.main.first { $0.id == "badDate" }?.isCarryover == false)
}

@Test func fridaySurfacesWeekendDeadlinesAndMarksWeekendFlag() {
    let friday = Day.nextWorkday("2026-12-17") // 2026-12-18
    #expect(friday == "2026-12-18")

    let tasks = [
        DailyPlanTask(id: "backlogA", abcde: .A, value: 10, estimateMin: 30),
        DailyPlanTask(id: "dueMon", abcde: .B, value: 5, dueDate: local(2026, 12, 21, 10), estimateMin: 30),
        DailyPlanTask(id: "dueNextSat", abcde: .B, value: 4, dueDate: local(2026, 12, 26, 10), estimateMin: 30),
        DailyPlanTask(id: "dueSun", abcde: .B, value: 2, dueDate: local(2026, 12, 20, 12), estimateMin: 30),
        DailyPlanTask(id: "dueSat", abcde: .A, value: 2, dueDate: local(2026, 12, 19, 12), estimateMin: 30),
        DailyPlanTask(id: "dueFri", abcde: .C, value: 1, dueDate: local(2026, 12, 18, 17), estimateMin: 30),
    ]
    let plan = DailyPlan.suggest(tasks: tasks, date: friday, capacityMin: 360)

    #expect(plan.frog?.id == "dueFri")
    #expect(plan.frog?.dueOnWeekend == false)
    #expect(plan.main.map(\.id) == ["dueSat", "dueSun", "backlogA", "dueMon", "dueNextSat"])
    #expect(plan.main[0].reason == .dueWeekend)
    #expect(plan.main[0].dueOnWeekend == true)
    #expect(plan.main[1].reason == .dueWeekend)
    #expect(plan.main[1].dueOnWeekend == true)
    #expect(plan.main[3].dueOnWeekend == false)
    #expect(plan.main[4].reason == .priorityB)
    #expect(plan.main[4].dueOnWeekend == true)

    // On Thursday, Saturday deadline is not yet in the due tier, but still flagged dueOnWeekend
    let thuPlan = DailyPlan.suggest(tasks: [
        DailyPlanTask(id: "backlogA", abcde: .A, value: 5, estimateMin: 30),
        DailyPlanTask(id: "dueSat", abcde: .B, value: 5, dueDate: local(2026, 12, 19, 12), estimateMin: 30),
    ], date: "2026-12-17", capacityMin: 360)
    #expect(thuPlan.frog?.id == "backlogA")
    #expect(thuPlan.main.first?.id == "dueSat")
    #expect(thuPlan.main.first?.reason == .priorityB)
    #expect(thuPlan.main.first?.dueOnWeekend == true)
}

@Test func fridayEveningToMondayAndWeekendDatePlanning() {
    // Planning at end of Friday targets Monday (nextWorkday)
    let monday = Day.nextWorkday("2026-12-18")
    #expect(monday == "2026-12-21")

    let monPlan = DailyPlan.suggest(tasks: [
        DailyPlanTask(id: "friCarry", abcde: .A, plannedDate: "2026-12-18", estimateMin: 60),
        DailyPlanTask(id: "satOverdue", abcde: .B, dueDate: local(2026, 12, 19, 18), estimateMin: 30),
    ], date: monday, capacityMin: 360)
    #expect(monPlan.frog?.id == "satOverdue")
    #expect(monPlan.frog?.reason == .overdue)
    #expect(monPlan.frog?.dueOnWeekend == true)
    #expect(monPlan.main.map(\.id) == ["friCarry"])
    #expect(monPlan.carryover.map(\.id) == ["friCarry"])

    // Planning directly on Saturday does not pull Sunday into the due tier
    let satPlan = DailyPlan.suggest(tasks: [
        DailyPlanTask(id: "backlogA", abcde: .A, estimateMin: 30),
        DailyPlanTask(id: "dueSun", abcde: .B, dueDate: local(2026, 12, 20, 18), estimateMin: 30),
    ], date: "2026-12-19", capacityMin: 360)
    #expect(satPlan.frog?.id == "backlogA")
    #expect(satPlan.main.first?.reason == .priorityB)
    #expect(satPlan.main.first?.dueOnWeekend == true)
}

@Test func overloadedCapacityPackingAndOversizedFrog() {
    // Overflow & fitting a smaller task into remaining capacity
    let tasks = [
        DailyPlanTask(id: "t1", abcde: .A, abcdeRank: 1, estimateMin: 90),
        DailyPlanTask(id: "t2", abcde: .A, abcdeRank: 2, estimateMin: 60),
        DailyPlanTask(id: "t3", abcde: .B, estimateMin: nil), // fallback 30 fits in remaining 30m
        DailyPlanTask(id: "t4", abcde: .C, estimateMin: 45),
    ]
    let plan = DailyPlan.suggest(tasks: tasks, date: "2026-12-17", capacityMin: 120)
    #expect(plan.frog?.id == "t1")
    #expect(plan.main.map(\.id) == ["t3"])
    #expect(plan.remaining.map(\.id) == ["t2", "t4"])
    #expect(plan.remaining.map(\.overCapacity) == [true, true])
    #expect(plan.plannedMinutes == 120)
    #expect(!plan.isOverCapacity)
    #expect(plan.hasOverflow)

    // Single task larger than capacity is still selected as frog and marks isOverCapacity
    let huge = DailyPlan.suggest(tasks: [
        DailyPlanTask(id: "big", abcde: .A, estimateMin: 180),
        DailyPlanTask(id: "small", abcde: .B, estimateMin: 30),
    ], date: "2026-12-17", capacityMin: 120)
    #expect(huge.frog?.id == "big")
    #expect(huge.main.isEmpty)
    #expect(huge.remaining.map(\.id) == ["small"])
    #expect(huge.plannedMinutes == 180)
    #expect(huge.isOverCapacity)
    #expect(huge.hasOverflow)

    // Zero capacity puts everything into remaining
    let zero = DailyPlan.suggest(tasks: tasks, date: "2026-12-17", capacityMin: 0)
    #expect(zero.frog == nil)
    #expect(zero.main.isEmpty)
    #expect(zero.remaining.count == 4)
    #expect(zero.hasOverflow)
}

@Test func deTasksNeverAutoSuggestedAndAnnotatedInitWorks() {
    // Even overdue D/E tasks are never auto-suggested
    let onlyDE = DailyPlan.suggest(tasks: [
        DailyPlanTask(id: "d", abcde: .D, value: 20, dueDate: local(2026, 12, 16)),
        DailyPlanTask(id: "e", abcde: .E, value: 30, dueDate: local(2026, 12, 17)),
    ], date: "2026-12-17", capacityMin: 360)
    #expect(onlyDE.frog == nil)
    #expect(onlyDE.main.isEmpty)
    #expect(onlyDE.remaining.map(\.id) == ["d", "e"])

    // Manually scheduled D task stays in main (not auto-picked as frog); explicit frogDate wins
    let manualD = DailyPlan.suggest(tasks: [
        DailyPlanTask(id: "dSched", abcde: .D, plannedDate: "2026-12-17", estimateMin: 30),
        DailyPlanTask(id: "a", abcde: .A, estimateMin: 30),
    ], date: "2026-12-17", capacityMin: 360)
    #expect(manualD.frog?.id == "a")
    #expect(manualD.main.map(\.id) == ["dSched"])

    // Annotated convenience init preserves priority value and fields
    let annotated = Priority.annotate([
        PTask(id: "a", title: "Write tests", abcde: .A, impact: 9, effort: 3),
    ], goals: [:], now: local(2026, 12, 17, 9))
    let candidate = DailyPlanTask(annotated: annotated[0], plannedDate: "2026-12-17", estimateMin: 45)
    let plan = DailyPlan.suggest(tasks: [candidate], date: "2026-12-17", capacityMin: 360)
    #expect(plan.frog?.id == "a")
    #expect(plan.frog?.estimatedMin == 45)
    #expect(plan.frog?.reason == .scheduled)
}

@Test func defaultPlanDateAndWeekdayNames() {
    // Before 15:00 -> today; at/after 15:00 -> next workday
    #expect(DailyPlan.defaultPlanYmd(now: local(2026, 12, 17, 14, 59)) == "2026-12-17") // Thu morning -> Thu
    #expect(DailyPlan.defaultPlanYmd(now: local(2026, 12, 17, 15, 0)) == "2026-12-18")  // Thu 15:00 -> Fri
    #expect(DailyPlan.defaultPlanYmd(now: local(2026, 12, 18, 14, 30)) == "2026-12-18") // Fri 14:30 -> Fri
    #expect(DailyPlan.defaultPlanYmd(now: local(2026, 12, 18, 15, 0)) == "2026-12-21")  // Fri 15:00 -> Mon
    #expect(DailyPlan.defaultPlanYmd(now: local(2026, 12, 18, 17, 0)) == "2026-12-21")  // Fri 17:00 -> Mon
    #expect(DailyPlan.defaultPlanYmd(now: local(2026, 12, 19, 16, 0)) == "2026-12-21")  // Sat 16:00 -> Mon
    #expect(DailyPlan.defaultPlanYmd(now: local(2026, 12, 20, 18, 0)) == "2026-12-21")  // Sun 18:00 -> Mon
    #expect(Day.ymd(DailyPlan.defaultPlanDate(now: local(2026, 12, 18, 17, 0))) == "2026-12-21")

    // Weekday names in vi and en (2026-12-14 is Monday ... 2026-12-20 is Sunday)
    let viExpected = ["thứ Hai", "thứ Ba", "thứ Tư", "thứ Năm", "thứ Sáu", "thứ Bảy", "Chủ Nhật"]
    let enExpected = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    for i in 0..<7 {
        let d = Day.addDays("2026-12-14", i)
        #expect(Day.weekdayName(d, language: "vi") == viExpected[i])
        #expect(Day.weekdayName(d, language: "en") == enExpected[i])
    }
    #expect(Day.shortWeekday("2026-12-21", language: "vi") == "T2")
    #expect(Day.shortWeekday("2026-12-21", language: "en") == "Mon")
    #expect(Day.isFriday("2026-12-18"))
    #expect(!Day.isFriday("2026-12-17"))
}

@Test func fridayAfternoonWeekendDeadlineWarnings() {
    let tasks = [
        DailyPlanTask(id: "sat", title: "Sat task", abcde: .B, dueDate: local(2026, 12, 19, 17)),
        DailyPlanTask(id: "sun", title: "Sun task", abcde: .A, dueDate: local(2026, 12, 20, 10)),
        DailyPlanTask(id: "mon", title: "Mon task", abcde: .A, dueDate: local(2026, 12, 21, 17)),
        DailyPlanTask(id: "doneSat", title: "Done sat", status: .done, abcde: .A, dueDate: local(2026, 12, 19, 12)),
    ]

    // Friday 17:00 closing for Monday -> warns about Sat & Sun open tasks (ordered by dueDate asc)
    let friEvening = DailyPlan.fridayWeekendWarnings(tasks: tasks, targetDate: "2026-12-21", now: local(2026, 12, 18, 17, 0))
    #expect(friEvening.map(\.id) == ["sat", "sun"])

    // Thursday 17:00 planning for Friday -> warns about upcoming weekend
    let thuEveningForFri = DailyPlan.fridayWeekendWarnings(tasks: tasks, targetDate: "2026-12-18", now: local(2026, 12, 17, 17, 0))
    #expect(thuEveningForFri.map(\.id) == ["sat", "sun"])

    // Thursday 10:00 planning for Thursday -> no Friday weekend warning
    let thuMorning = DailyPlan.fridayWeekendWarnings(tasks: tasks, targetDate: "2026-12-17", now: local(2026, 12, 17, 10, 0))
    #expect(thuMorning.isEmpty)

    // Monday 17:00 planning for Tuesday -> no warning
    let monEvening = DailyPlan.fridayWeekendWarnings(tasks: tasks, targetDate: "2026-12-22", now: local(2026, 12, 21, 17, 0))
    #expect(monEvening.isEmpty)
}

@Test func draftCloseOfDayScenariosAndCommit() {
    // Scenario 1: No task has a planned date yet -> suggest + swap frog + commit
    let noDateTasks = [
        DailyPlanTask(id: "a1", title: "A1", abcde: .A, abcdeRank: 1, value: 8, estimateMin: 90),
        DailyPlanTask(id: "b1", title: "B1", abcde: .B, value: 5, estimateMin: 60),
        DailyPlanTask(id: "d1", title: "D1", abcde: .D, value: 9, estimateMin: 30),
    ]
    let s1 = DailyPlan.suggest(tasks: noDateTasks, date: "2026-12-21", capacityMin: 360)
    var d1 = DailyPlanDraft.from(suggestion: s1, nextWorkday: "2026-12-21")
    #expect(d1.frogId == "a1")
    #expect(d1.mainIds == ["b1"])
    d1.swapFrog(to: "b1")
    #expect(d1.frogId == "b1")
    #expect(d1.mainIds == ["a1"])
    let c1 = d1.commitChanges(existingTasks: noDateTasks)
    #expect(c1.date == "2026-12-21")
    #expect(c1.frogId == "b1")
    #expect(c1.scheduleOnDate == ["b1", "a1"])
    #expect(c1.rescheduleOther.isEmpty)
    #expect(c1.clearSchedule.isEmpty)

    // Scenario 2: Carryover tasks from today & earlier days with all 3 choices
    let carryoverTasks = [
        DailyPlanTask(id: "todayA", title: "Today A", abcde: .A, plannedDate: "2026-12-18", frogDate: "2026-12-18", estimateMin: 60),
        DailyPlanTask(id: "oldB", title: "Old B", abcde: .B, plannedDate: "2026-12-17", estimateMin: 45),
        DailyPlanTask(id: "oldC", title: "Old C", abcde: .C, plannedDate: "2026-12-16", estimateMin: 30),
        DailyPlanTask(id: "alreadyMon", title: "Already Mon", abcde: .B, plannedDate: "2026-12-21", estimateMin: 60),
    ]
    let s2 = DailyPlan.suggest(tasks: carryoverTasks, date: "2026-12-21", capacityMin: 360)
    var d2 = DailyPlanDraft.from(suggestion: s2, nextWorkday: "2026-12-21")
    #expect(d2.carryoverChoices["todayA"] == .nextWorkday)
    #expect(d2.carryoverChoices["oldB"] == .nextWorkday)
    #expect(d2.carryoverChoices["oldC"] == .nextWorkday)

    // Move oldB to another date, send oldC to backlog, remove alreadyMon from Monday
    d2.setCarryover("oldB", choice: .otherDate("2026-12-23"))
    d2.setCarryover("oldC", choice: .backlog)
    d2.removeFromPlan("alreadyMon")
    let c2 = d2.commitChanges(existingTasks: carryoverTasks)
    #expect(c2.frogId == nil) // alreadyMon was frog; removed
    #expect(c2.scheduleOnDate == ["todayA"])
    #expect(c2.rescheduleOther == ["oldB": "2026-12-23"])
    #expect(c2.clearSchedule == ["alreadyMon", "oldC"])

    // Scenario 3: Overloaded capacity -> overflow, adding pushes over capacity, swapping fixes it
    let heavyTasks = [
        DailyPlanTask(id: "h1", abcde: .A, abcdeRank: 1, estimateMin: 180),
        DailyPlanTask(id: "h2", abcde: .A, abcdeRank: 2, estimateMin: 150),
        DailyPlanTask(id: "h3", abcde: .B, estimateMin: 90),
        DailyPlanTask(id: "h4", abcde: .C, estimateMin: 30),
    ]
    let est = Dictionary(uniqueKeysWithValues: heavyTasks.map { ($0.id, DailyPlan.effectiveEstimate($0.estimateMin).minutes) })
    let s3 = DailyPlan.suggest(tasks: heavyTasks, date: "2026-12-21", capacityMin: 360)
    var d3 = DailyPlanDraft.from(suggestion: s3, nextWorkday: "2026-12-21")
    #expect(d3.frogId == "h1")
    #expect(d3.mainIds == ["h2", "h4"]) // 180 + 150 + 30 = 360; h3 overflowed
    #expect(!d3.isOverCapacity(estimatesById: est))

    d3.addToPlan("h3") // 360 + 90 = 450 > 360
    #expect(d3.plannedMinutes(estimatesById: est) == 450)
    #expect(d3.isOverCapacity(estimatesById: est))

    d3.swapMain("h2", with: "h3") // already in main -> remove h2 cleanly or remove h3 then swap
    // Verify clean swap from remaining:
    var d3b = DailyPlanDraft.from(suggestion: s3, nextWorkday: "2026-12-21")
    d3b.swapMain("h2", with: "h3") // 180 + 90 + 30 = 300 <= 360
    #expect(d3b.mainIds == ["h3", "h4"])
    #expect(d3b.plannedMinutes(estimatesById: est) == 300)
    #expect(!d3b.isOverCapacity(estimatesById: est))
}

@Test func sampleDataRealisticCloseOfDayVerification() {
    // Mirrors Sample.swift tasks at 17:00 on Thu 2026-12-17 closing for Fri 2026-12-18
    let now = local(2026, 12, 17, 17, 0)
    let target = DailyPlan.defaultPlanYmd(now: now)
    #expect(target == "2026-12-18")
    #expect(Day.weekdayName(target, language: "vi") == "thứ Sáu")

    let sampleTasks = [
        DailyPlanTask(id: "core", title: "Core switch", abcde: .A, abcdeRank: 1, value: 9,
                      dueDate: local(2026, 12, 18, 17), plannedDate: "2026-12-17", frogDate: "2026-12-17", estimateMin: 120),
        DailyPlanTask(id: "offboard", title: "Offboarding script", abcde: .A, abcdeRank: 2, value: 8,
                      dueDate: local(2026, 12, 21, 17), plannedDate: "2026-12-17", estimateMin: 150),
        DailyPlanTask(id: "wazuh", title: "Wazuh alerts", abcde: .A, abcdeRank: 3, value: 8,
                      dueDate: local(2026, 12, 17, 17), plannedDate: "2026-12-17", estimateMin: 60),
        DailyPlanTask(id: "vlan", title: "VLAN plan", abcde: .B, abcdeRank: 1, value: 7,
                      dueDate: local(2026, 12, 27, 17), estimateMin: 180),
        DailyPlanTask(id: "grafana", title: "Grafana WAN", abcde: .B, abcdeRank: 2, value: 6, estimateMin: 90),
        DailyPlanTask(id: "license", title: "M365 license", abcde: .B, abcdeRank: 3, value: 6,
                      plannedDate: "2026-12-18", estimateMin: 75),
        DailyPlanTask(id: "fortigate", title: "Fortigate firmware", abcde: .C, value: 6,
                      dueDate: local(2026, 12, 19, 17), estimateMin: 45),
        DailyPlanTask(id: "cka", title: "CKA reading", abcde: .C, value: 5, estimateMin: 50),
        DailyPlanTask(id: "wifi", title: "Guest Wi-Fi", abcde: .D, value: 2, dueDate: local(2026, 12, 18, 17), estimateMin: 15),
        DailyPlanTask(id: "nas", title: "Clean NAS", abcde: .E, value: 2, estimateMin: 60),
    ]

    let warnings = DailyPlan.fridayWeekendWarnings(tasks: sampleTasks, targetDate: target, now: now)
    #expect(warnings.map(\.id) == ["fortigate"])

    let suggestion = DailyPlan.suggest(tasks: sampleTasks, date: target, capacityMin: 360)
    #expect(suggestion.carryover.map(\.id) == ["wazuh", "core", "offboard"])
    #expect(suggestion.hasOverflow)
    #expect(!suggestion.isOverCapacity)
    #expect(suggestion.plannedMinutes <= 360)

    // Forcing overflowed carryover into nextWorkday pushes over 360m (overloaded)
    let est = Dictionary(uniqueKeysWithValues: sampleTasks.map { ($0.id, DailyPlan.effectiveEstimate($0.estimateMin).minutes) })
    var draft = DailyPlanDraft.from(suggestion: suggestion, nextWorkday: target)
    draft.setCarryover("offboard", choice: .nextWorkday)
    #expect(draft.isOverCapacity(estimatesById: est))

    // Sending offboard to another date resolves overload cleanly
    draft.setCarryover("offboard", choice: .otherDate("2026-12-21"))
    #expect(!draft.isOverCapacity(estimatesById: est))
    draft.swapFrog(to: "core")
    let commit = draft.commitChanges(existingTasks: sampleTasks)
    #expect(commit.frogId == "core")
    #expect(commit.scheduleOnDate.contains("core"))
    #expect(commit.rescheduleOther["offboard"] == "2026-12-21")
}

@Test func todaySnapshotCommittedScenarioAndOrdering() {
    let today = "2026-12-17" // Thursday
    let tasks = [
        DailyPlanTask(id: "frog", title: "Big frog", abcde: .A, abcdeRank: 1, value: 9,
                      plannedDate: today, frogDate: today, estimateMin: 90),
        DailyPlanTask(id: "c1", title: "Committed C", abcde: .C, value: 4,
                      plannedDate: today, estimateMin: nil), // fallback 30
        DailyPlanTask(id: "a2", title: "Committed A2", abcde: .A, abcdeRank: 2, value: 7,
                      plannedDate: today, estimateMin: 60),
        DailyPlanTask(id: "b1", title: "Committed B1", abcde: .B, value: 6,
                      plannedDate: today, estimateMin: 45),
        DailyPlanTask(id: "doneToday", title: "Already done", status: .done, abcde: .B,
                      plannedDate: today, estimateMin: 30),
        DailyPlanTask(id: "otherA", title: "Unplanned A", abcde: .A, value: 8, estimateMin: 60),
        DailyPlanTask(id: "otherFri", title: "Planned Friday", abcde: .B, plannedDate: "2026-12-18", estimateMin: 30),
        DailyPlanTask(id: "sub", title: "Subtask", parent: "frog", abcde: .A, plannedDate: today),
        DailyPlanTask(id: "arch", title: "Archived", status: .archived, abcde: .A, plannedDate: today),
    ]

    let snap = DailyPlan.todaySnapshot(tasks: tasks, today: today, capacityMin: 360)
    #expect(snap.mode == .committed)
    #expect(snap.nextWorkday == "2026-12-18")
    #expect(snap.frog?.id == "frog")
    #expect(snap.committedOpen.map(\.id) == ["a2", "b1", "c1"])
    #expect(snap.committedDone.map(\.id) == ["doneToday"])
    #expect(snap.otherOpen.map(\.id) == ["otherA", "otherFri"])
    #expect(snap.remainingMinutes == 90 + 60 + 45 + 30)
    #expect(snap.suggestion == nil)
    #expect(!snap.noOpenTasksAtAll)

    // Frog already eaten while other committed tasks remain open -> still .committed
    var eatenFrog = tasks
    eatenFrog[0].status = .done
    let snapEaten = DailyPlan.todaySnapshot(tasks: eatenFrog, today: today, capacityMin: 360)
    #expect(snapEaten.mode == .committed)
    #expect(snapEaten.frog?.id == "frog")
    #expect(snapEaten.frog?.status == .done)
    #expect(snapEaten.committedOpen.map(\.id) == ["a2", "b1", "c1"])
    #expect(snapEaten.committedDone.map(\.id) == ["frog", "doneToday"])
    #expect(snapEaten.remainingMinutes == 60 + 45 + 30)
}

@Test func todaySnapshotUnplannedSuggestsAndCommitTransitionsToCommitted() {
    let today = "2026-12-17" // Thursday
    let tasks = [
        DailyPlanTask(id: "carryA", title: "Carryover A", abcde: .A, value: 8,
                      plannedDate: "2026-12-16", estimateMin: 90),
        DailyPlanTask(id: "dueToday", title: "Due today B", abcde: .B, value: 6,
                      dueDate: local(2026, 12, 17, 17), estimateMin: 60),
        DailyPlanTask(id: "backlogB", title: "Backlog B", abcde: .B, value: 5, estimateMin: 60),
        DailyPlanTask(id: "overflowC", title: "Overflow C", abcde: .C, value: 2, estimateMin: 90),
        DailyPlanTask(id: "dTask", title: "Delegate D", abcde: .D, value: 9, estimateMin: 30),
    ]

    let snap = DailyPlan.todaySnapshot(tasks: tasks, today: today, capacityMin: 180)
    #expect(snap.mode == .unplanned)
    #expect(snap.frog == nil)
    #expect(snap.committedOpen.isEmpty)
    #expect(snap.suggestion != nil)
    #expect(snap.suggestion?.frog?.id == "dueToday")
    #expect(snap.suggestion?.main.map(\.id) == ["carryA"])
    #expect(snap.remainingMinutes == 150)
    // Other open excludes suggested frog + main
    #expect(snap.otherOpen.map(\.id) == ["backlogB", "overflowC", "dTask"])

    // Agreeing to the suggestion produces a commit that transitions into .committed
    let draft = DailyPlanDraft.from(suggestion: snap.suggestion!, nextWorkday: today)
    let commit = draft.commitChanges(existingTasks: tasks)
    #expect(commit.date == today)
    #expect(commit.frogId == "dueToday")
    #expect(commit.scheduleOnDate == ["dueToday", "carryA"])

    let afterCommit = tasks.map { t -> DailyPlanTask in
        var copy = t
        if commit.scheduleOnDate.contains(t.id) { copy.plannedDate = today }
        if commit.frogId == t.id { copy.frogDate = today }
        return copy
    }
    let committedSnap = DailyPlan.todaySnapshot(tasks: afterCommit, today: today, capacityMin: 180)
    #expect(committedSnap.mode == .committed)
    #expect(committedSnap.frog?.id == "dueToday")
    #expect(committedSnap.committedOpen.map(\.id) == ["carryA"])
    #expect(committedSnap.otherOpen.map(\.id) == ["backlogB", "overflowC", "dTask"])
}

@Test func todaySnapshotAllDoneWithAndWithoutBacklog() {
    let today = "2026-12-17" // Thursday

    // Case A: All committed tasks for today are done, while backlog still has open tasks
    let committedAllDone = [
        DailyPlanTask(id: "frog", title: "Frog", status: .done, abcde: .A, plannedDate: today, frogDate: today, estimateMin: 90),
        DailyPlanTask(id: "main1", title: "Main 1", status: .done, abcde: .B, plannedDate: today, estimateMin: 60),
        DailyPlanTask(id: "backlog", title: "Backlog", status: .todo, abcde: .B, estimateMin: 45),
    ]
    let snapA = DailyPlan.todaySnapshot(tasks: committedAllDone, today: today, capacityMin: 360)
    #expect(snapA.mode == .allDone)
    #expect(snapA.frog?.id == "frog")
    #expect(snapA.committedOpen.isEmpty)
    #expect(snapA.committedDone.map(\.id) == ["frog", "main1"])
    #expect(snapA.otherOpen.map(\.id) == ["backlog"])
    #expect(snapA.remainingMinutes == 0)
    #expect(!snapA.noOpenTasksAtAll)
    #expect(snapA.suggestion == nil)

    // Case B: No open tasks anywhere
    let nothingOpen = [
        DailyPlanTask(id: "old", title: "Old done", status: .done, abcde: .A, plannedDate: "2026-12-15"),
    ]
    let snapB = DailyPlan.todaySnapshot(tasks: nothingOpen, today: today, capacityMin: 360)
    #expect(snapB.mode == .allDone)
    #expect(snapB.committedDone.isEmpty)
    #expect(snapB.otherOpen.isEmpty)
    #expect(snapB.noOpenTasksAtAll)

    // Case C: Completely empty task list
    let snapEmpty = DailyPlan.todaySnapshot(tasks: [], today: today, capacityMin: 360)
    #expect(snapEmpty.mode == .allDone)
    #expect(snapEmpty.noOpenTasksAtAll)
}

@Test func todaySnapshotWeekendRestAndMondayPreview() {
    let sat = "2026-12-19"
    let sun = "2026-12-20"
    let mon = "2026-12-21"

    let tasks = [
        DailyPlanTask(id: "monFrog", title: "Monday frog", abcde: .A, abcdeRank: 1, value: 9,
                      plannedDate: mon, frogDate: mon, estimateMin: 120),
        DailyPlanTask(id: "monB", title: "Monday B", abcde: .B, value: 5, plannedDate: mon, estimateMin: 60),
        DailyPlanTask(id: "monA2", title: "Monday A2", abcde: .A, abcdeRank: 2, value: 7, plannedDate: mon, estimateMin: nil),
        DailyPlanTask(id: "backlog", title: "Backlog", abcde: .C, value: 3, estimateMin: 45),
        DailyPlanTask(id: "monDone", title: "Mon already done", status: .done, abcde: .A, plannedDate: mon),
    ]

    for weekendDay in [sat, sun] {
        let snap = DailyPlan.todaySnapshot(tasks: tasks, today: weekendDay, capacityMin: 360)
        #expect(snap.mode == .weekend)
        #expect(snap.nextWorkday == mon)
        #expect(snap.suggestion == nil) // does not push planning on weekend
        #expect(snap.mondayFrog?.id == "monFrog")
        #expect(snap.mondayMain.map(\.id) == ["monA2", "monB"])
        #expect(snap.mondayMinutes == 120 + 30 + 60)
        #expect(snap.otherOpen.map(\.id) == ["backlog"])
    }

    // Weekend with nothing committed for Monday yet -> still calm .weekend, empty Monday list
    let noMon = [
        DailyPlanTask(id: "backlog", title: "Backlog", abcde: .A, value: 9, estimateMin: 60),
    ]
    let snapNoMon = DailyPlan.todaySnapshot(tasks: noMon, today: sat, capacityMin: 360)
    #expect(snapNoMon.mode == .weekend)
    #expect(snapNoMon.nextWorkday == mon)
    #expect(snapNoMon.mondayFrog == nil)
    #expect(snapNoMon.mondayMain.isEmpty)
    #expect(snapNoMon.mondayMinutes == 0)
    #expect(snapNoMon.suggestion == nil)
    #expect(snapNoMon.otherOpen.map(\.id) == ["backlog"])
}
