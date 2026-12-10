import Foundation
import Testing
@testable import FrogCore

@Test func logMinutesHandlesOpenLogs() {
    #expect(Reports.logMinutes(start: local(2026, 12, 1, 9), end: local(2026, 12, 1, 10)) == 60)
    #expect(Reports.logMinutes(start: local(2026, 12, 1, 9), end: nil, now: local(2026, 12, 1, 9, 30)) == 30)
    #expect(Reports.logMinutes(start: local(2026, 12, 1, 10), end: local(2026, 12, 1, 9)) == 0)
}

@Test func weekReportAggregates() {
    let tasks = [
        RTask(id: "a", status: .done, top20: true, abcde: .A, quadrant: .Q2, completedAt: local(2026, 12, 1, 12), estimateMin: 60, frogDate: "2026-11-30"),
        RTask(id: "a1", status: .todo, parent: "a", abcde: .B, quadrant: .Q4),
        RTask(id: "b", status: .todo, top20: false, abcde: .C, quadrant: .Q4, frogDate: "2026-12-01"),
    ]
    let logs = [
        RLog(task: "a", start: local(2026, 12, 1, 9), end: local(2026, 12, 1, 10), kind: .pomodoro, pomodoroCompleted: true, interruptions: 2),
        RLog(task: "a1", start: local(2026, 12, 2, 9), end: local(2026, 12, 2, 9, 30)),
        RLog(task: "b", start: local(2026, 12, 2, 14), end: local(2026, 12, 2, 14, 30)),
        RLog(task: "b", start: local(2026, 12, 8, 9), end: local(2026, 12, 8, 10)),
    ]
    let r = Reports.week(start: "2026-11-30", logs: logs, tasks: tasks)
    #expect(r.totalMinutes == 120)
    #expect(r.topMinutes == 90)
    #expect(r.topPct == 75)
    #expect(r.daily[1].top20 == 60)
    #expect(r.daily[2].top20 == 30)
    #expect(r.daily[2].other == 30)
    #expect(r.byAbcde["A"] == 90)
    #expect(r.byAbcde["C"] == 30)
    #expect(r.byQuadrant["Q2"] == 90)
    #expect(r.pomodoros == 1)
    #expect(r.interruptions == 2)
    #expect(r.frogsSet == 2)
    #expect(r.frogsEaten == 1)
    #expect(r.doneCount == 1)
    #expect(r.estimateAccuracy == 100)
}

@Test func dayHelpers() {
    #expect(Day.weekStart("2026-12-10") == "2026-12-07") // Thursday -> Monday
    #expect(Day.weekStart("2026-12-13") == "2026-12-07") // Sunday
    #expect(Day.addDays("2026-12-31", 1) == "2027-01-01")
    #expect(Day.ymd(local(2026, 3, 9, 23, 59)) == "2026-03-09")
    #expect(Day.isYmd("2026-12-01") && !Day.isYmd("2026-12-1"))
    #expect(HM.isValid("08:30") && !HM.isValid("24:00") && !HM.isValid("8:30"))
}
