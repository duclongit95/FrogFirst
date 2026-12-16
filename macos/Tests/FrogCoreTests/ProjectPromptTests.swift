import Foundation
import Testing
@testable import FrogCore

@Test func secretFilesAreNeverPicked() {
    #expect(Secrets.isSecretFile(".env"))
    #expect(Secrets.isSecretFile("config/.env.production"))
    #expect(Secrets.isSecretFile("certs/app.pfx"))
    #expect(Secrets.isSecretFile("id_rsa"))
    #expect(Secrets.isSecretFile("client-secret.json"))
    #expect(!Secrets.isSecretFile("README.md"))
    let picked = ContextFiles.pick(["src/a.swift", "README.md", ".env", "docs/setup.md", "CLAUDE.md", "Package.swift", "sub/README.md", "key.pem"])
    #expect(picked == ["CLAUDE.md", "README.md", "Package.swift", "sub/README.md", "docs/setup.md"])
}

@Test func redactsSecrets() {
    let text = """
    $clientSecret = "abcDEF123456789xyz"
    password: hunter2hunter2
    token=ghp_abcdefghijklmnopqrstuvwxyz0123456789
    Server=db;User Id=sa;Password=P@ssw0rd!;
    key AKIAABCDEFGHIJKLMNOP and sk-ant-api03-abcdefghijklmnopqrstuvwxyz
    -----BEGIN RSA PRIVATE KEY-----
    MIIE
    -----END RSA PRIVATE KEY-----
    normal text stays
    """
    let (out, n) = Secrets.redact(text)
    #expect(n >= 6)
    #expect(!out.contains("hunter2hunter2"))
    #expect(!out.contains("ghp_abcdef"))
    #expect(!out.contains("P@ssw0rd"))
    #expect(!out.contains("AKIAABCDEFGHIJKLMNOP"))
    #expect(!out.contains("MIIE"))
    #expect(out.contains("normal text stays"))
    #expect(Secrets.redact("nothing here").1 == 0)
}

@Test func treeAndClip() {
    #expect(ContextFiles.tree(["b/c.txt", "a.md", "b"]) == "a.md\nb\n  c.txt")
    #expect(ContextFiles.clip("abcdef", 3) == "abc\n… [truncated]")
}

@Test func composePromptContainsContextRulesAndRisk() {
    var i = ComposeInput()
    i.projectName = "M365 scripts"; i.notes = "Use certificates, never client secrets"; i.risk = "production"
    i.request = "Write offboarding"; i.openTasks = ["A1 Offboarding script"]; i.target = .chatgpt; i.language = "en"
    i.clarifyAnswers = [(q: "Tenant?", a: "dev tenant")]
    i.previousPrompt = "old prompt"; i.feedback = "shorter"
    let p = ProjectAI.composePrompt(i)
    #expect(p.contains("Use certificates, never client secrets"))
    #expect(p.contains("PRODUCTION"))
    #expect(p.contains("WITHOUT access to my files"))
    #expect(p.contains("Q: Tenant?"))
    #expect(p.contains("old prompt") && p.contains("shorter"))
    #expect(ProjectAI.clarifyPrompt(i).contains("\"questions\""))
    let rules = ProjectAI.runRules(folder: "/p", risk: "production", allowWrite: false, language: "vi")
    #expect(rules.contains("Read-only") && rules.contains("-WhatIf") && rules.contains("Vietnamese"))
}

@Test func normalizeComposeAndQuestions() throws {
    let raw = try AIPlanLogic.extractJSON("""
    ```json
    {"title":"","prompt":"# Goal\\nDo it","criteria":["Tests pass",""],"assumptions":["PS7"],"questions":[],
     "tasks":[{"title":"Write module","abcde":"a","estimateMin":9999,"steps":["Create file"]},{"title":""}]}
    ```
    """)
    let r = ProjectAI.normalizeCompose(raw)
    #expect(r.title == "# Goal")
    #expect(r.prompt == "# Goal\nDo it")
    #expect(r.criteria == ["Tests pass"])
    #expect(r.tasks == [SuggestedTask(title: "Write module", abcde: "A", estimateMin: 960, steps: ["Create file"])])
    #expect(ProjectAI.normalizeQuestions(["questions": ["Q1", "", "Q2"]]) == ["Q1", "Q2"])
}

@Test func templatesAndDiff() {
    #expect(ProjectAI.fill("Do {{task}} in {{project}} {{x}}", ["task": "T", "project": "P"]) == "Do T in P {{x}}")
    #expect(ProjectAI.variables(in: "{{a}} {{ b }} {{a}}") == ["a", "b"])
    #expect(ProjectAI.lineDiff("a\nb\nc", "a\nx\nc") == ["  a", "- b", "+ x", "  c"])
    #expect(ProjectAI.stripFence("```markdown\n# Hi\n```") == "# Hi\n")
}

@Test func summaryVerifyReviewChain() {
    let s = ProjectAI.summaryMarkdown(["title": "Did X", "done": ["a"], "decisions": [], "files": ["f.ps1"], "next": ["n"]], language: "vi")
    #expect(s.title == "Did X")
    #expect(s.body.contains("**Đã làm**\n- a") && s.body.contains("f.ps1") && !s.body.contains("Quyết định"))
    let v = ProjectAI.normalizeVerify(["passed": true, "results": [["criterion": "c1", "ok": true], ["criterion": "c2", "ok": false, "note": "missing"]], "summary": "s"])
    #expect(!v.passed, "one failed criterion fails the check")
    #expect(ProjectAI.verifyMarkdown(v).contains("❌ c2 — missing"))
    #expect(ProjectAI.verifyPrompt(criteria: ["c1"], output: "o", diff: "", language: "en").contains("- c1"))
    let r = ProjectAI.reviewMarkdown(["status": "bad", "summary": "ok", "next": ["Do A"], "frog": "Do A"], language: "en")
    #expect(r.status == "on_track" && r.frog == "Do A" && r.body.contains("🐸 Do A"))
    #expect(ProjectAI.reviewPrompt(projectName: "P", notes: "", openTasks: ["t"], doneTasks: [], log: [], milestones: [],
                                   minutesThisWeek: 30, stalledDays: 2, language: "vi").contains("- t"))
    let chain = ProjectAI.defaultChain(writer: .claude, reviewer: .agy)
    #expect(chain.map(\.name) == ["plan", "implement", "review", "fix"])
    #expect(chain[2].agent == .agy && !chain[2].allowWrite)
    let step = ProjectAI.chainStepPrompt(step: "review", base: "B", previous: [(step: "implement", output: "did")], language: "en")
    #expect(step.contains("STEP 3") && step.contains("Output of step \"implement\""))
}
