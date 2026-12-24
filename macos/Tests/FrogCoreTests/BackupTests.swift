import Foundation
import Testing
@testable import FrogCore

private let windowsBackup = """
{ "app": "FrogFirst", "version": 1,
  "settings": { "language": "en", "urgentDays": 3, "pomodoroWork": 999, "aiPlanTime": "7h", "keyAreas": ["Net", " ", "K8s"] },
  "goals": [ { "_id": {"$oid": "64b000000000000000000001"}, "title": "Learn K8s", "priority": 3, "horizon": "decade" },
             { "id": "g-no-title" } ],
  "tasks": [
    { "_id": "t1", "title": "Install kind", "goal": "64b000000000000000000001", "abcde": "A", "impact": "8", "effort": 2,
      "timeBlock": {"start": "08:30", "end": "09:30"}, "plannedDate": "2026-12-10", "status": "doing", "dueDate": "2026-12-11T10:00:00.000Z" },
    { "_id": "t2", "title": "Sub", "parent": "t1", "abcde": "Z", "quadrant": "Q9", "goal": "missing" },
    { "_id": "t3", "title": "Orphan", "parent": "nope", "dueDate": {"$date": "2026-12-01T00:00:00Z"} }
  ],
  "timelogs": [ { "_id": "l1", "task": "t1", "start": "2026-12-10T01:30:00Z", "end": "2026-12-10T02:00:00Z", "kind": "pomodoro", "pomodoroCompleted": true },
                { "_id": "l2", "task": "gone", "start": "2026-12-10T03:00:00Z" }, { "_id": "bad" } ],
  "runs": [ { "_id": "r1", "task": "t1", "agentId": "codex", "status": "running" } ]
}
"""

@Test func parsesWindowsBackupLeniently() throws {
    let b = try Backup.parse(Data(windowsBackup.utf8))
    #expect(b.settings?.language == "en")
    #expect(b.settings?.urgentDays == 3)
    #expect(b.settings?.pomodoroWork == 25, "out of range -> default")
    #expect(b.settings?.aiPlanTime == "07:30")
    #expect(b.settings?.keyAreas == ["Net", "K8s"])
    #expect(b.goals.count == 1)
    #expect(b.goals[0].id == "64b000000000000000000001")
    #expect(b.goals[0].horizon == "quarter")
    #expect(b.tasks.count == 3)
    let t1 = b.tasks[0]
    #expect(t1.goal == "64b000000000000000000001")
    #expect(t1.impact == 8)
    #expect(t1.blockStart == "08:30" && t1.blockEnd == "09:30")
    #expect(t1.status == .doing)
    #expect(t1.dueDate != nil)
    #expect(b.tasks[1].parent == "t1")
    #expect(b.tasks[1].abcde == nil && b.tasks[1].quadrant == nil && b.tasks[1].goal == nil)
    #expect(b.tasks[2].parent == nil, "dangling parent dropped")
    #expect(b.tasks[2].dueDate != nil, "extended JSON date")
    #expect(b.logs.count == 2)
    #expect(b.logs[1].task == nil)
    #expect(b.runs[0].status == "cancelled", "live runs cannot survive an import")
    #expect(b.ideas == nil)
    #expect(b.report.skipped == 2)
}

@Test func rejectsForeignFiles() {
    #expect(throws: BackupError.notFrogFirst) { try Backup.parse(Data(#"{"app":"Other"}"#.utf8)) }
    #expect(throws: BackupError.notJSON) { try Backup.parse(Data("nope".utf8)) }
    #expect(throws: BackupError.unsupportedVersion(2)) { try Backup.parse(Data(#"{"app":"FrogFirst","version":2}"#.utf8)) }
}

@Test func exportRoundTrips() throws {
    var b = try Backup.parse(Data(windowsBackup.utf8))
    var idea = BIdea(id: "i1", title: "M365 health check"); idea.firstSteps = ["Draft offer"]; idea.goal = "64b000000000000000000001"
    b.ideas = [idea]
    let again = try Backup.parse(try Backup.export(b))
    #expect(again.settings == b.settings)
    #expect(again.goals == b.goals)
    #expect(again.tasks == b.tasks)
    #expect(again.logs == b.logs)
    #expect(again.runs == b.runs)
    #expect(again.ideas == b.ideas)
}

@Test func projectsRoundTrip() throws {
    var b = try Backup.parse(Data(windowsBackup.utf8))
    #expect(b.projectData == nil)
    var pd = ProjectData()
    var p = BProject(id: "p1", name: "M365 scripts"); p.folder = "~/Desktop/Projects/m365"; p.risk = "production"; p.links = ["https://learn.microsoft.com"]
    pd.projects = [p]
    var m = BMilestone(id: "m1", project: "p1", title: "v1"); m.done = true
    pd.milestones = [m, BMilestone(id: "m2", project: "ghost", title: "x")]
    var pr = BPrompt(id: "pr1", project: "p1", title: "Offboarding"); pr.criteria = ["WhatIf"]; pr.isTemplate = true
    pd.prompts = [pr]
    var l = BProjectLog(id: "l1", project: "p1"); l.kind = "run"; l.body = "done"
    pd.logs = [l]
    b.projectData = pd
    b.tasks[0].project = "p1"
    let again = try Backup.parse(try Backup.export(b))
    #expect(again.projectData?.projects == [p])
    #expect(again.projectData?.milestones == [m], "milestone of a missing project dropped")
    #expect(again.projectData?.prompts == [pr])
    #expect(again.projectData?.logs == [l])
    #expect(again.tasks[0].project == "p1")
}

@Test func backupFolderSettingRoundTrips() {
    #expect(BSettings().backupFolder == "~/Desktop/Projects/FrogFirst/backups")
    var s = BSettings(); s.backupFolder = "~/Backups/FrogFirst"
    #expect(Backup.settings(s.dictionary).backupFolder == "~/Backups/FrogFirst")
    #expect(Backup.settings(["backupFolder": ""]).backupFolder == BSettings().backupFolder)
}

@Test func autoAgentSettingRoundTripAndStayV1Compatible() throws {
    let def = BSettings()
    #expect(def.aiAutoAgent == "claude")
    #expect(def.devinModel == "swe-2-1-max")

    // Old version 1 backup without new keys falls back to defaults
    let legacy = try Backup.parse(Data(windowsBackup.utf8))
    #expect(legacy.settings?.aiAutoAgent == "claude")

    // Valid values round-trip through dictionary and full backup export/parse
    var s = BSettings()
    s.aiAutoAgent = "agy"
    let parsed = Backup.settings(s.dictionary)
    #expect(parsed.aiAutoAgent == "agy")
    #expect(Backup.settings(["aiAutoAgent": "devin", "devinModel": "swe-2-1-high"]).devinModel == "swe-2-1-high")
    #expect(Backup.settings(["aiAutoAgent": "devin"]).aiAutoAgent == "devin")
    #expect(Backup.settings([:]).devinModel == DevinModels.defaultModel)
    // An AI that is no longer supported falls back to Claude
    #expect(Backup.settings(["aiAutoAgent": "codex"]).aiAutoAgent == "claude")
    #expect(Backup.settings(["aiAutoAgent": "antigravity"]).aiAutoAgent == "claude")
    #expect(Backup.settings(["aiAutoAgent": "invalid"]).aiAutoAgent == "claude")

    var b = legacy
    b.settings = s
    let exported = try Backup.export(b)
    let root = try JSONSerialization.jsonObject(with: exported) as? [String: Any]
    #expect(root?["version"] as? Int == 1)
    let again = try Backup.parse(exported)
    #expect(again.settings?.aiAutoAgent == "agy")
}
