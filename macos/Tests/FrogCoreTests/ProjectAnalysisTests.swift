import Foundation
import Testing
@testable import FrogCore

@Test func analyzePromptContainsRequestRulesAndContext() {
    var i = ComposeInput()
    i.projectName = "M365 scripts"; i.risk = "production"; i.request = "Tự động offboard nhân viên nghỉ việc"
    i.openTasks = ["[A] Viết script tắt tài khoản (todo)"]
    i.language = "vi"
    let p = ProjectAI.analyzePrompt(i, previous: #"{"tasks":[]}"#)
    #expect(p.contains("Tự động offboard"))
    #expect(p.contains("-WhatIf"))
    #expect(p.contains("Viết script tắt tài khoản"))
    #expect(p.contains("Vietnamese"))
    #expect(p.contains("previous analysis"))
}

@Test func normalizeAnalysisMapsDepsFrogAndDropsDuplicates() {
    let raw: [String: Any] = [
        "goal": "Offboard an toàn", "summary": "Tóm tắt",
        "questions": ["Giữ mailbox bao lâu?"],
        "tasks": [
            ["title": "Viết script tắt tài khoản", "abcde": "A"],             // already exists → dropped
            ["title": "Thu thập yêu cầu", "abcde": "b", "estimateMin": 30, "agent": "me"],
            ["title": "Viết script", "abcde": "A", "impact": 15, "effort": 0, "dependsOn": [2, 1, 9], "agent": "Claude Code", "milestone": "v1"],
            ["title": "Viết script", "abcde": "C"],                             // duplicate → dropped
            ["title": "Review", "abcde": "x", "dependsOn": ["3"], "agent": "antigravity", "estimateMin": 5000],
            ["title": "Viết test", "abcde": "B", "dependsOn": [5], "agent": "Devin CLI", "estimateMin": 40],
            ["title": ""],
        ],
        "frog": 3, "firstStep": "Mở Entra admin",
    ]
    let a = ProjectAI.normalizeAnalysis(raw, existingTitles: ["viết script tắt tài khoản"])
    #expect(a.tasks.map(\.title) == ["Thu thập yêu cầu", "Viết script", "Review", "Viết test"])
    #expect(a.tasks[0].abcde == "B")
    #expect(a.tasks[1].impact == 10 && a.tasks[1].effort == 1)
    #expect(a.tasks[1].dependsOn == [0])          // #2 → index 0; #1 dropped; #9 unknown
    #expect(a.tasks[1].agent == "claude")
    #expect(a.tasks[2].agent == "agy")
    #expect(a.tasks[2].abcde == "B")              // invalid letter → B
    #expect(a.tasks[2].dependsOn == [1])
    #expect(a.tasks[2].estimateMin == 960)
    #expect(a.tasks[3].agent == "devin")
    #expect(a.tasks[3].dependsOn == [2])
    #expect(ProjectAI.agentName("Unknown AI") == "me")
    #expect(a.frog == 1)
    #expect(a.milestones == ["v1"])
    #expect(a.totalMinutes == 30 + 50 + 960 + 40)
    let md = ProjectAI.analysisMarkdown(a, request: "offboard", language: "vi")
    #expect(md.contains("2. [A] Viết script · 50′ 🐸 ← #1"))
    #expect(md.contains("Mở Entra admin"))
}

@Test func analysisFrogFallsBackToFirstA() {
    let a = ProjectAI.normalizeAnalysis(["tasks": [["title": "x", "abcde": "C"], ["title": "y", "abcde": "A"]]])
    #expect(a.frog == 1)
    #expect(ProjectAI.normalizeAnalysis([:]).frog == nil)
}

@Test func describePromptAndNormalize() {
    let p = ProjectAI.describePrompt(projectName: "FrogFirst", folder: "~/x", risk: "internal", digest: "Package.swift",
                                     existingDescription: "", existingNotes: "- Commit in English", language: "vi")
    #expect(p.contains("Commit in English"))
    #expect(p.contains("Vietnamese"))
    let r = ProjectAI.normalizeDescribe(["description": "App quản lý việc", "notes": "```markdown\n## Stack\n- Swift\napi_key = abcdef123456\n```"])
    #expect(r.description == "App quản lý việc")
    #expect(r.notes.hasPrefix("## Stack"))
    #expect(!r.notes.contains("abcdef123456"))
    #expect(ProjectAI.normalizeDescribe([:]).notes.isEmpty)
}
