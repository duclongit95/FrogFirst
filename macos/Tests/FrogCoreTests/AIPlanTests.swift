import Foundation
import Testing
@testable import FrogCore

private let NOW = local(2026, 12, 11, 7, 30)

private func sampleCtx() -> (payload: [String: Any], keys: PlanKeys, tasks: [String: PlanTaskInput]) {
    let tasks = [
        PlanTaskInput(id: "b-id", title: "B task", abcde: .B, value: 2),
        PlanTaskInput(id: "a-id", title: "A task", goal: "g-id", abcde: .A, value: 1, estimateMin: 90),
        PlanTaskInput(id: "late", title: "Overdue C", abcde: .C, due: local(2026, 12, 9)),
        PlanTaskInput(id: "done", title: "Done", status: .done),
    ]
    let goals = [PlanGoalInput(id: "g-id", title: "Goal"), PlanGoalInput(id: "old", title: "Old", status: "achieved")]
    let c = AIPlanLogic.context(date: "2026-12-11", tasks: tasks, goals: goals, settings: BSettings(), note: "meeting 14:00", now: NOW)
    return (c.payload, c.keys, Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) }))
}

@Test func contextUsesShortKeysOverdueFirst() {
    let c = sampleCtx()
    #expect(c.keys.taskById == ["T1": "late", "T2": "a-id", "T3": "b-id"])
    #expect(c.keys.goalById == ["G1": "g-id"])
    let tasks = c.payload["tasks"] as! [[String: Any]]
    #expect(tasks[0]["overdue"] as? Bool == true)
    #expect(tasks[1]["goal"] as? String == "G1")
    #expect(c.payload["note"] as? String == "meeting 14:00")
    let prompt = AIPlanLogic.prompt(payload: c.payload, language: "vi")
    #expect(prompt.contains("\"key\":\"T1\""))
    #expect(!prompt.contains("a-id"), "database ids never leak")
    #expect(prompt.contains("in Vietnamese"))
    #expect(prompt.contains("claude|agy|devin|antigravity"))
}

@Test func extractJSONPrefersFence() throws {
    let a = try AIPlanLogic.extractJSON("Sure!\n```json\n{\"a\":1}\n```\nbye {not json}")
    #expect(a["a"] as? Int == 1)
    let b = try AIPlanLogic.extractJSON("prefix {\"b\": {\"c\": 2}} suffix")
    #expect((b["b"] as? [String: Any])?["c"] as? Int == 2)
    #expect(throws: AIPlanLogic.ExtractError.notFound) { try AIPlanLogic.extractJSON("no json here") }
}

@Test func normHmVariants() {
    #expect(AIPlanLogic.normHm("9:5") == "09:05")
    #expect(AIPlanLogic.normHm("09:05:00") == "09:05")
    #expect(AIPlanLogic.normHm(905) == "09:05")
    #expect(AIPlanLogic.normHm("25:00") == nil)
    #expect(AIPlanLogic.normHm("x") == nil)
}

@Test func normalizePlanMapsKeysAndAddsFrog() throws {
    let c = sampleCtx()
    let raw = try AIPlanLogic.extractJSON("""
    {"summary":"ok","frog":{"task":"t2","reason":"most important"},
     "schedule":[{"task":"T3","start":"10:30","end":"9:00","abcde":"b"},{"task":"T3","start":"11:00"},{"task":"T99","start":"12:00"},
                 {"task":"T1","start":"13:00","end":"13:30","pomodoros":99}],
     "delegate":[{"task":"T3","agent":"Claude","reason":"r"},{"task":"T3","agent":"x"}],
     "defer":[{"task":"T1"}],"eliminate":[],
     "goals":[{"goal":"G1","status":"weird","comment":"c"},{"goal":"G9"}],
     "newTasks":[{"title":"New","goal":"G1","abcde":"z","estimateMin":9999},{"title":""}],
     "risks":["r1",""],"tips":["t1"]}
    """)
    let p = AIPlanLogic.normalize(raw, keys: c.keys, tasks: c.tasks, workdayStart: "08:30", pomodoroWork: 25)
    #expect(p.frog?.task == "a-id")
    #expect(p.schedule.map(\.task) == ["a-id", "b-id", "late"], "frog auto-added first, sorted by start")
    #expect(p.schedule[0].autoAdded && p.schedule[0].start == "08:30" && p.schedule[0].end == "10:00")
    #expect(p.schedule[1].end == "11:20", "bad end replaced by start + 50")
    #expect(p.schedule[1].abcde == "B")
    #expect(p.schedule[2].pomodoros == 16)
    #expect(p.delegate.count == 1 && p.delegate[0].agent == "claude")
    #expect(p.deferred.map(\.task) == ["late"])
    #expect(p.goals == [PlanGoalReview(goal: "g-id", status: "on_track", comment: "c")])
    #expect(p.newTasks.count == 1 && p.newTasks[0].abcde == "B" && p.newTasks[0].estimateMin == 480 && p.newTasks[0].goal == "g-id")
    #expect(p.risks == ["r1"])
    #expect(p.totalMinutes == 90 + 50 + 30)
    let keys = AIPlanLogic.toKeys(p, keys: c.keys)
    #expect((keys["frog"] as? [String: Any])?["task"] as? String == "T2")
    let data = try JSONEncoder().encode(p)
    #expect(try JSONDecoder().decode(DayPlan.self, from: data) == p)
}

@Test func assistAndIdeas() {
    let a = AIPlanLogic.normalizeAssist(["abcde": "a", "impact": 12, "effort": "3", "estimateMin": 1, "consequence": " x ",
                                         "steps": ["Do", ["title": "Write"], ""], "reasoning": "r"])
    #expect(a == AIPlanLogic.Assist(abcde: .A, impact: 10, effort: 3, estimateMin: 5, consequence: "x", steps: ["Do", "Write"], reasoning: "r"))
    let p = AIPlanLogic.assistPrompt(title: "T", description: "", goalTitle: nil, goalPriority: nil, keyArea: "", due: nil, abcde: nil,
                                     impact: 5, effort: 5, estimateMin: nil, consequence: "", existingSteps: [], pomodoroMin: 25, language: "en")
    #expect(p.contains("in English") && p.contains("\"title\":\"T\""))
    var input = AIPlanLogic.IdeaInput(); input.count = 50; input.capital = "100tr"
    let ip = AIPlanLogic.ideasPrompt(input)
    #expect(ip.contains("Suggest 10 concrete"))
    #expect(ip.contains("NOT reveal my identity"))
    #expect(ip.contains("invest extra capital: 100tr"))
    let ideas = AIPlanLogic.normalizeIdeas(["ideas": [["title": "A", "potential": "HIGH", "effort": "x", "firstSteps": ["s1"]],
                                                     ["title": "a"], ["title": "Old one"], ["title": ""]]], avoid: ["old one"])
    #expect(ideas.map(\.title) == ["A"])
    #expect(ideas[0].potential == "high" && ideas[0].effort == "m" && ideas[0].firstSteps == ["s1"])
}
