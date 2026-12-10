import Foundation
import Testing
@testable import FrogCore

private let NOW = local(2026, 12, 5, 10)

@Test func goalAndAbcdeWeights() {
    #expect(Priority.goalWeight(nil) == 0.9)
    #expect(Priority.goalWeight(PGoal(id: "g", priority: 1)) == 1.0)
    #expect(Priority.goalWeight(PGoal(id: "g", priority: 2)) == 1.25)
    #expect(Priority.goalWeight(PGoal(id: "g", priority: 3)) == 1.5)
    #expect(Priority.abcdeWeight(.A) == 1.5)
    #expect(Priority.abcdeWeight(.E) == 0.3)
    #expect(Priority.abcdeWeight(nil) == 1.0)
}

@Test func taskValueFormula() {
    #expect(Priority.taskValue(PTask(id: "t", abcde: .A, impact: 8, effort: 4), goal: PGoal(id: "g", priority: 3)) == 2 * 1.5 * 1.5)
    #expect(abs(Priority.taskValue(PTask(id: "t", abcde: .C, impact: 5, effort: 5), goal: nil) - 0.72) < 1e-9)
    #expect(Priority.taskValue(PTask(id: "t", abcde: .A), goal: PGoal(id: "g", priority: 1)) == 1.5)
    #expect(Priority.taskValue(PTask(id: "t", abcde: .A, impact: 50, effort: 0), goal: PGoal(id: "g", priority: 1)) == 15)
}

@Test func topCountIsCeil20PercentMin1() {
    #expect([0, 1, 5, 6, 10, 11].map(Priority.topCount) == [0, 1, 1, 2, 2, 3])
}

@Test func urgentUsesEndOfDayPlusUrgentDays() {
    let cutoff = Priority.urgentCutoff(now: NOW, urgentDays: 2)
    #expect(Day.calendar.component(.day, from: cutoff) == 7)
    #expect(Day.calendar.component(.hour, from: cutoff) == 23)
    #expect(Priority.isUrgent(PTask(id: "t", dueDate: local(2026, 12, 7, 23)), now: NOW))
    #expect(!Priority.isUrgent(PTask(id: "t", dueDate: local(2026, 12, 8)), now: NOW))
    #expect(Priority.isUrgent(PTask(id: "t", dueDate: local(2026, 11, 1)), now: NOW), "overdue counts as urgent")
    #expect(!Priority.isUrgent(PTask(id: "t"), now: NOW))
}

@Test func importantIsABOrImpact7() {
    #expect(Priority.isImportant(PTask(id: "t", abcde: .A)))
    #expect(Priority.isImportant(PTask(id: "t", abcde: .B)))
    #expect(Priority.isImportant(PTask(id: "t", abcde: .C, impact: 7)))
    #expect(!Priority.isImportant(PTask(id: "t", abcde: .C, impact: 6)))
}

@Test func suggestQuadrantRules() {
    let soon = local(2026, 12, 6)
    #expect(Priority.suggestQuadrant(PTask(id: "t", abcde: .E, impact: 10, dueDate: soon), now: NOW) == .Q4)
    #expect(Priority.suggestQuadrant(PTask(id: "t", abcde: .D, impact: 10), now: NOW) == .Q3)
    #expect(Priority.suggestQuadrant(PTask(id: "t", abcde: .A, dueDate: soon), now: NOW) == .Q1)
    #expect(Priority.suggestQuadrant(PTask(id: "t", abcde: .B), now: NOW) == .Q2)
    #expect(Priority.suggestQuadrant(PTask(id: "t", abcde: .C, dueDate: soon), now: NOW) == .Q3)
    #expect(Priority.suggestQuadrant(PTask(id: "t", abcde: .C), now: NOW) == .Q4)
}

@Test func annotateMarksTop20AmongOpenTopLevelAndOverrideWins() {
    let goals = ["g1": PGoal(id: "g1", priority: 3)]
    let tasks = [
        PTask(id: "t1", status: .todo, abcde: .A, impact: 9, effort: 2, goal: "g1"),
        PTask(id: "t2", status: .todo, abcde: .C, impact: 3, effort: 6),
        PTask(id: "t3", status: .done, abcde: .A, impact: 10, effort: 1),
        PTask(id: "t4", status: .todo, abcde: .A, impact: 10, effort: 1, parent: "t1"),
        PTask(id: "t5", status: .doing, abcde: .B, impact: 5, effort: 5, quadrant: .Q1),
    ]
    let out = Priority.annotate(tasks, goals: goals, now: NOW)
    let by = Dictionary(uniqueKeysWithValues: out.map { ($0.id, $0) })
    #expect(by["t1"]!.top20)
    #expect(!by["t3"]!.top20, "done tasks excluded")
    #expect(!by["t4"]!.top20, "sub-tasks excluded")
    #expect(out.filter(\.top20).count == 1)
    #expect(by["t5"]!.suggestedQuadrant == .Q2)
    #expect(by["t5"]!.effectiveQuadrant == .Q1)
}

@Test func suggestFrogPrefersARankThenValue() {
    let tasks = Priority.annotate([
        PTask(id: "a1", abcde: .A, abcdeRank: 2, impact: 10, effort: 1),
        PTask(id: "a2", abcde: .A, abcdeRank: 1, impact: 2, effort: 9),
        PTask(id: "b1", abcde: .B, impact: 10, effort: 1),
    ], goals: [:], now: NOW)
    #expect(Priority.suggestFrog(tasks)?.id == "a2")
    let noA = Priority.annotate([
        PTask(id: "b1", abcde: .B, impact: 4, effort: 4),
        PTask(id: "c1", abcde: .C, impact: 10, effort: 1),
    ], goals: [:], now: NOW)
    #expect(Priority.suggestFrog(noA)?.id == "c1")
    #expect(Priority.suggestFrog([]) == nil)
}

@Test func compareAbcdeLetterRankValue() {
    let list = [
        Annotated(task: PTask(id: "1", abcde: .B), value: 9),
        Annotated(task: PTask(id: "2", abcde: .A), value: 1),
        Annotated(task: PTask(id: "3", abcde: .A, abcdeRank: 1), value: 0.5),
        Annotated(task: PTask(id: "4"), value: 99),
    ]
    #expect(stableSorted(list, by: Priority.compareAbcde).map(\.id) == ["3", "2", "1", "4"])
}

@Test func paretoCurveIsCumulative() {
    let tasks = [("x", 6.0), ("y", 3.0), ("z", 1.0)].map { Annotated(task: PTask(id: $0.0), value: $0.1) }
    let c = Priority.paretoCurve(tasks)
    #expect(c.map(\.cumPct) == [60, 90, 100])
    #expect(c.map(\.top) == [true, false, false])
    #expect(Priority.topValueShare(tasks) == 60)
    #expect(Priority.top20(tasks).first?.id == "x")
    #expect(Priority.paretoCurve([]).isEmpty)
    #expect(Priority.topValueShare([]) == 0)
}

@Test func valueByGoalSumsOpenTopLevel() {
    let out = Reports.valueByGoal([
        Annotated(task: PTask(id: "1", goal: "g1"), value: 2),
        Annotated(task: PTask(id: "2", status: .done, goal: "g1"), value: 9),
        Annotated(task: PTask(id: "3"), value: 1),
        Annotated(task: PTask(id: "4", goal: "g1", parent: "x"), value: 5),
    ])
    #expect(out == [GoalValue(goal: "g1", value: 2), GoalValue(goal: nil, value: 1)])
}
