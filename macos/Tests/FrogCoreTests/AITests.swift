import Foundation
import Testing
@testable import FrogCore

private let HOME = "/Users/me"

@Test func delegatePromptContainsTaskAndRules() {
    var p = DelegateInput(title: "Write offboarding script")
    p.goalTitle = "Automate M365"; p.keyArea = "Microsoft 365"; p.abcde = .A
    p.consequence = "Leavers keep access"; p.description = "Use Graph"; p.steps = ["Register app", "Revoke licences"]
    p.workdir = "/Users/me/Desktop/Projects/m365"; p.allowWrite = false; p.language = "en"
    let s = AIPrompt.delegate(p)
    #expect(s.hasPrefix("# Task: Write offboarding script"))
    #expect(s.contains("- Goal: Automate M365"))
    #expect(s.contains("2. Revoke licences"))
    #expect(s.contains("Read-only: do NOT modify"))
    #expect(s.contains("(/Users/me/Desktop/Projects/m365)"))
    #expect(s.hasSuffix("- Reply in English."))
    p.allowWrite = true; p.language = "vi"
    #expect(AIPrompt.delegate(p).contains("You may create and edit files"))
    #expect(AIPrompt.delegate(p).hasSuffix("Vietnamese (tiếng Việt)."))
}

@Test func cliArgsNeverContainPromptText() {
    let c = CLIArgs.build(agent: .claude, allowWrite: false, model: "sonnet", plan: true, taskFile: nil)
    #expect(c == ["-p", "--output-format", "text", "--model", "sonnet", "--disallowedTools", "Edit", "Write", "NotebookEdit", "Bash",
                  "--no-session-persistence"])
    #expect(CLIArgs.build(agent: .claude, allowWrite: true, model: nil, plan: false, taskFile: nil)
            == ["-p", "--output-format", "text", "--permission-mode", "acceptEdits"])
    let g = CLIArgs.build(agent: .agy, allowWrite: true, model: nil, plan: false, taskFile: ".frogfirst/tasks/r1.md", extra: ["--x"])
    #expect(g.prefix(5) == ["--output-format", "text", "--dangerously-skip-permissions", "--sandbox", "--x"])
    #expect(g.last!.contains(".frogfirst/tasks/r1.md"))
    // help text without the flag → flag omitted
    #expect(!CLIArgs.build(agent: .claude, allowWrite: false, model: nil, plan: true, taskFile: nil, help: "usage: claude -p")
        .contains("--disallowedTools"))
}

@Test func devinArgsUseThePromptFileAndPermissionModes() {
    #expect(AgentId.devin.isCLI && AgentId.devin.usesTaskFile && !AgentId.claude.usesTaskFile)
    let read = CLIArgs.build(agent: .devin, allowWrite: false, model: DevinModels.defaultModel, plan: true, taskFile: ".frogfirst/tasks/r1.md")
    #expect(read == ["-p", "--prompt-file", ".frogfirst/tasks/r1.md", "--respect-workspace-trust", "false",
                     "--permission-mode", "auto", "--model", "swe-2-1-max"])
    let write = CLIArgs.build(agent: .devin, allowWrite: true, model: nil, plan: false, taskFile: "t.md", help: "usage: devin --prompt-file")
    #expect(write == ["-p", "--prompt-file", "t.md", "--permission-mode", "accept-edits"])
}

@Test func devinModelsAreParsedAndResolved() {
    let json = #"{"models":[{"id":"swe-2-1-medium","label":"SWE-2.1 Medium"},{"id":"swe-2-1-max-priority"},{"id":"gpt-6.2-sol","url":"https://x.dev/a-b"}]}"#
    let ids = DevinModels.parse(json)
    #expect(ids == ["swe-2-1-medium", "swe-2-1-max-priority", "gpt-6.2-sol"])
    #expect(DevinModels.resolve("", available: []) == "swe-2-1-max")
    #expect(DevinModels.resolve("swe-2-1-max-priority", available: ["swe-2-1-priority-max"]) == "swe-2-1-priority-max")
    #expect(DevinModels.resolve("swe-2-1-medium", available: ids) == "swe-2-1-medium")
    // never silently switched to a weaker effort or a billed tier
    #expect(DevinModels.resolve("", available: ["swe-2-1", "swe-2-1-max-priority"]) == "swe-2-1-max")
    #expect(DevinModels.isListed("swe-2-1-max-priority", available: ids) == true)
    #expect(DevinModels.isListed("swe-2-1-max-priority", available: []) == nil)
    #expect(DevinModels.similar(to: "swe-2-1-max", available: ids) == ["swe-2-1-medium", "swe-2-1-max-priority"])
}

@Test func pathExpansionAndRules() {
    #expect(PathRules.expand("~/Desktop/Projects/", home: HOME) == "/Users/me/Desktop/Projects")
    #expect(PathRules.expand("$HOME/a/../b", home: HOME) == "/Users/me/b")
    #expect(PathRules.expand("${WORK}/x", home: HOME, env: ["WORK": "/tmp/w"]) == "/tmp/w/x")
    #expect(PathRules.isInside("/a/b/c", "/a/b"))
    #expect(!PathRules.isInside("/a/bc", "/a/b"))
    #expect(PathRules.deniedReason("/Users/me", home: HOME) != nil)
    #expect(PathRules.deniedReason("/Users/me/.ssh/keys", home: HOME) != nil)
    #expect(PathRules.deniedReason("/Users/me/Library/Mail", home: HOME) != nil)
    #expect(PathRules.deniedReason("/Users/me/Desktop/Projects/x", home: HOME) == nil)
}

@Test func workdirCheck() {
    let roots = ["~/Desktop/Projects", "~"] // "~" is denied and ignored
    let exists: (String) -> Bool = { $0 != "/Users/me/Desktop/Projects/nope" }
    #expect(PathRules.check("~/Desktop/Projects/app", roots: roots, home: HOME, exists: exists) == .ok("/Users/me/Desktop/Projects/app"))
    #expect(PathRules.check("~/Documents/x", roots: roots, home: HOME, exists: exists)
            == .outside(workdir: "/Users/me/Documents/x", allowable: ["/Users/me/Desktop/Projects"]))
    #expect(PathRules.check("~/.aws", roots: roots, home: HOME, exists: exists) == .denied(workdir: "/Users/me/.aws", reason: "/Users/me/.aws is protected"))
    #expect(PathRules.check("~/Desktop/Projects/nope", roots: roots, home: HOME, exists: exists) == .missing("/Users/me/Desktop/Projects/nope"))
    #expect(PathRules.check("  ", roots: roots, home: HOME, exists: exists) == .required)
}

@Test func hintsAndExitErrors() {
    #expect(AIHints.hint(agent: .claude, text: "Not logged in · Please run /login").contains("/login"))
    #expect(AIHints.hint(agent: .agy, text: "Error 429: quota exceeded").contains("agy usage"))
    #expect(AIHints.hint(agent: .claude, text: "all good") == "")
    #expect(AIHints.hint(agent: .devin, text: "Error: unauthenticated").contains("devin auth login"))
    #expect(AIHints.hint(agent: .devin, text: "Refusing to run in an untrusted workspace").contains("Trust"))
    #expect(AIHints.hint(agent: .devin, text: "unknown model swe-9").contains("devin models list"))
    let empty = AIHints.emptyAnswerError(agent: .devin, output: " \n")
    #expect(empty != nil && AIHints.hint(agent: .devin, text: empty ?? "") != "")
    #expect(AIHints.emptyAnswerError(agent: .devin, output: "OK") == nil)
    #expect(AIHints.emptyAnswerError(agent: .claude, output: "") == nil)
    #expect(AIHints.exitError(code: 1, output: "a\nb\nc\nd\ne\n") == "exit code 1: b\nc\nd\ne")
    #expect(AIHints.exitError(code: 2, output: "") == "exit code 2: (no output)")
}

@Test func delegateIncludesProjectNotesAndStepsMarker() {
    var i = DelegateInput(title: "Viết logic")
    i.steps = ["Thêm hàm", "Viết test"]
    i.projectName = "FrogFirst"; i.projectNotes = "## Quy ước\n- Code tiếng Anh"; i.projectRisk = "production"
    let p = AIPrompt.delegate(i)
    #expect(p.contains("## Project: FrogFirst"))
    #expect(p.contains("Code tiếng Anh"))
    #expect(p.contains("-WhatIf"))
    #expect(p.contains(AIPrompt.stepsMarker))
    #expect(!AIPrompt.delegate(DelegateInput(title: "x")).contains(AIPrompt.stepsMarker))
}

@Test func parsesStepsDone() {
    let out = "Done.\nFROGFIRST_STEPS_DONE: 1, 3\nsome\n`FROGFIRST_STEPS_DONE: 2,4,9`"
    #expect(AIPrompt.stepsDone(in: out, count: 4) == [1, 3])
    #expect(AIPrompt.stepsDone(in: "FROGFIRST_STEPS_DONE: none", count: 3) == [])
    #expect(AIPrompt.stepsDone(in: "no marker", count: 3) == nil)
}

@Test func sandboxWrapsAgyAndKeepsPathsOutOfProfile() {
    let w = Sandbox.wrap(cmd: "/opt/homebrew/bin/agy", args: ["-p", "Read the task file"], workdir: "/Users/me/Desktop/Projects/My \"App\"", home: "/Users/me/")
    #expect(w.cmd == "/usr/bin/sandbox-exec")
    #expect(Array(w.args.prefix(2)) == ["-D", "W0=/Users/me/Desktop/Projects/My \"App\""])
    #expect(w.args.contains("W4=/Users/me/.gemini"))
    #expect(Array(w.args.suffix(3)) == ["/opt/homebrew/bin/agy", "-p", "Read the task file"])
    let profile = w.args[w.args.firstIndex(of: "-p")! + 1]
    #expect(profile.hasPrefix("(version 1)\n(allow default)\n(deny file-write*)"))
    #expect(!profile.contains("/Users/me"))
    let n = Sandbox.writable(workdir: "/x", home: "/Users/me").count
    #expect(profile.components(separatedBy: "(allow file-write*").count - 1 == n)
    #expect(!Sandbox.writable(workdir: "/x", home: "/Users/me").contains("/Users/me"))
}
