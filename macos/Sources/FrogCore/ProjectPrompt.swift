import Foundation

// Pure helpers for project work: context file selection, secret filtering, prompt composition,
// run summaries, CLAUDE.md generation, acceptance checks, chains and weekly reviews.

public enum Secrets {
    static let secretNames: [String] = [".env", ".npmrc", ".pypirc", ".netrc", "credentials", "id_rsa", "id_ed25519", "id_ecdsa"]
    static let secretExts: Set<String> = ["pem", "key", "pfx", "p12", "cer", "crt", "kdbx", "keychain", "jks", "ppk", "gpg", "asc"]

    /// Files never read into an AI context.
    public static func isSecretFile(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        let ext = (name as NSString).pathExtension
        if secretExts.contains(ext) { return true }
        if name.hasPrefix(".env") { return true }
        if secretNames.contains(where: { name == $0 || name.hasPrefix($0 + ".") }) { return true }
        return name.contains("secret") || name.contains("password") || name.contains("token")
    }

    static let patterns: [(String, String)] = [
        (#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----"#, "[REDACTED PRIVATE KEY]"),
        (#"\bAKIA[0-9A-Z]{16}\b"#, "[REDACTED]"),
        (#"\bgh[pousr]_[A-Za-z0-9]{30,}\b"#, "[REDACTED]"),
        (#"\bsk-(?:ant-)?[A-Za-z0-9_\-]{20,}\b"#, "[REDACTED]"),
        (#"\beyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\b"#, "[REDACTED JWT]"),
        (#"\bxox[baprs]-[A-Za-z0-9\-]{10,}\b"#, "[REDACTED]"),
        (#"(?i)\b(password|passwd|pwd|secret|client_?secret|api_?key|access_?key|token|auth)\b(\s*[:=]\s*)(["']?)[^\s"';,]{6,}\3"#, "$1$2$3[REDACTED]$3"),
        (#"(?i)(Password|Pwd|AccountKey|SharedAccessKey)=([^;\s]{4,})"#, "$1=[REDACTED]"),
    ]

    /// Masks strings that look like secrets. Returns the text and how many replacements were made.
    public static func redact(_ text: String) -> (String, Int) {
        var s = text
        var count = 0
        for (p, rep) in patterns {
            let re = try! NSRegularExpression(pattern: p)
            let n = re.numberOfMatches(in: s, range: NSRange(s.startIndex..., in: s))
            if n > 0 {
                count += n
                s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: rep)
            }
        }
        return (s, count)
    }
}

public enum ContextFiles {
    public static let skipDirs: Set<String> = [".git", "node_modules", ".build", "build", "dist", ".venv", "venv", "__pycache__",
                                                ".swiftpm", "DerivedData", "Pods", ".next", "target", ".frogfirst", ".idea", ".vscode",
                                                "coverage", ".terraform", "vendor", "logs", ".cache"]
    static let manifests: Set<String> = ["package.swift", "package.json", "pyproject.toml", "requirements.txt", "go.mod", "cargo.toml",
                                         "docker-compose.yml", "docker-compose.yaml", "compose.yaml", "makefile", "dockerfile",
                                         "chart.yaml", "kustomization.yaml", "main.tf", "ansible.cfg", "pom.xml", "build.gradle"]

    /// Picks the files worth reading (relative paths), most important first.
    public static func pick(_ paths: [String], max: Int = 12) -> [String] {
        func score(_ p: String) -> Int? {
            if Secrets.isSecretFile(p) { return nil }
            let name = (p as NSString).lastPathComponent.lowercased()
            let depth = p.split(separator: "/").count - 1
            if ["claude.md", "agents.md"].contains(name) { return 100 - depth }
            if name.hasPrefix("readme") { return depth == 0 ? 95 : 60 - depth }
            if ["contributing.md", "architecture.md", "plan.md", "notes.md", "todo.md", "changelog.md"].contains(name) { return 70 - depth }
            if manifests.contains(name) || name.hasSuffix(".psd1") || name.hasSuffix(".csproj") { return depth == 0 ? 80 : 55 - depth }
            if p.lowercased().hasPrefix("docs/") && name.hasSuffix(".md") { return 50 - depth }
            return nil
        }
        return Array(paths.compactMap { p in score(p).map { (p, $0) } }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.prefix(max).map(\.0))
    }

    /// Indented tree of relative paths (already filtered), capped.
    public static func tree(_ paths: [String], max: Int = 250) -> String {
        let sorted = paths.sorted()
        var lines = sorted.prefix(max).map { p -> String in
            let parts = p.split(separator: "/")
            return String(repeating: "  ", count: parts.count - 1) + parts.last!
        }
        if sorted.count > max { lines.append("… (\(sorted.count - max) more)") }
        return lines.joined(separator: "\n")
    }

    /// Text clipped to `max` characters with a marker.
    public static func clip(_ s: String, _ max: Int) -> String {
        s.count <= max ? s : String(s.prefix(max)) + "\n… [truncated]"
    }
}

public enum PromptTarget: String, CaseIterable, Sendable {
    case claudeCode = "claude-code", agy, devin, chatgpt, generic
    var guidance: String {
        switch self {
        case .claudeCode: return "Claude Code (an agentic coding CLI that works inside the project folder and can read, edit and run files). Reference concrete files/paths, say which commands to run to verify (tests, linters), and point to CLAUDE.md conventions."
        case .agy: return "Google Antigravity CLI (an agentic CLI working inside the project folder). Reference concrete files/paths and verification commands."
        case .devin: return "Devin CLI (an agentic coding CLI working inside the project folder that can read and edit files; shell commands may be refused). Reference concrete files/paths, verification commands, and AGENTS.md conventions."
        case .chatgpt: return "ChatGPT or another chat assistant WITHOUT access to my files. Inline every piece of context it needs (relevant file excerpts, versions, constraints) and ask for complete code blocks."
        case .generic: return "any capable AI assistant. Make it self-contained."
        }
    }
}

public struct ComposeInput: Sendable {
    public var projectName = "", description = "", folder = "", risk = "internal", notes = "", contextSummary = ""
    public var links: [String] = []
    public var digest = "" // folder tree, key files, git info (already redacted)
    public var attachments: [(name: String, text: String)] = []
    public var openTasks: [String] = []
    public var recentLog: [String] = []
    public var milestones: [String] = []
    public var request = ""
    public var target: PromptTarget = .claudeCode
    public var language = "vi"
    public var clarifyAnswers: [(q: String, a: String)] = []
    public var previousPrompt: String?
    public var feedback = ""
    public init() {}
}

public struct ComposeResult: Equatable, Sendable {
    public var title = "", prompt = ""
    public var criteria: [String] = [], assumptions: [String] = [], questions: [String] = []
    public var tasks: [SuggestedTask] = []
    public init() {}
}

public struct SuggestedTask: Equatable, Sendable {
    public var title: String, abcde: String, estimateMin: Int, steps: [String]
}

public enum ProjectAI {
    public static func lang(_ c: String) -> String { c == "en" ? "English" : "Vietnamese" }
    static func json(_ v: Any) -> String { AIPlanLogic.json(v) }

    public static func riskRules(_ risk: String) -> [String] {
        switch risk {
        case "production": return [
            "This project touches PRODUCTION systems. The generated prompt MUST require: a dry-run / -WhatIf / --check mode first and showing its output,",
            "a rollback plan, logging of every change, idempotent operations, a small pilot scope before the full run, and NO change to live systems without my explicit approval.",
        ]
        case "lab": return ["This is a lab / learning project: experiments are fine, but explain what each step teaches."]
        default: return ["This is an internal project: keep changes reviewable and avoid destructive operations."]
        }
    }

    public static func contextBlock(_ i: ComposeInput) -> String {
        var b: [String] = ["## Project: \(i.projectName)"]
        if !i.description.isEmpty { b.append(i.description) }
        if !i.folder.isEmpty { b.append("Folder: \(i.folder)") }
        b.append("Risk level: \(i.risk)")
        if !i.contextSummary.isEmpty { b += ["", "### Context summary", i.contextSummary] }
        if !i.notes.isEmpty { b += ["", "### Notes & conventions (must be followed)", i.notes] }
        if !i.milestones.isEmpty { b += ["", "### Milestones"] + i.milestones.map { "- \($0)" } }
        if !i.openTasks.isEmpty { b += ["", "### Open tasks"] + i.openTasks.prefix(40).map { "- \($0)" } }
        if !i.recentLog.isEmpty { b += ["", "### Project log (latest first)"] + i.recentLog.prefix(10).map { "- \($0)" } }
        if !i.links.isEmpty { b += ["", "### Links"] + i.links.map { "- \($0)" } }
        for a in i.attachments { b += ["", "### Attachment: \(a.name)", "```", a.text, "```"] }
        if !i.digest.isEmpty { b += ["", "### Folder snapshot", i.digest] }
        return b.joined(separator: "\n")
    }

    /// Step 1 (optional): ask clarifying questions.
    public static func clarifyPrompt(_ i: ComposeInput) -> String {
        [
            "You help me turn a request into a precise prompt for an AI agent. Before writing it, list the 3–5 most important questions whose answers would change the prompt (scope, constraints, environment, expected output). If the request is already clear, return an empty list.",
            "You may read files in the current folder to avoid asking what the code already answers. Do not change files or run commands.",
            "Write the questions in \(lang(i.language)). Reply with ONLY this JSON: { \"questions\": [\"…\"] }",
            "", contextBlock(i), "", "## My request", i.request,
        ].joined(separator: "\n")
    }

    /// Step 2: compose the working prompt.
    public static func composePrompt(_ i: ComposeInput) -> String {
        var p = [
            "You are a senior engineer and prompt engineer. Using the project context below (you may also read files in the current folder; do not change files or run commands), write ONE excellent prompt that I will give to \(i.target.guidance)",
            "",
            "The prompt you write must:",
            "- start with the goal in one or two sentences, then the relevant context (files, conventions from the notes, current state from the log), then numbered steps, constraints, and the expected deliverable;",
            "- follow the project's notes & conventions and never contradict them;",
            "- include a short 'Definition of done' checklist that matches the acceptance criteria you return;",
            "- end by asking the agent for a short summary of what it did, what is left and what I must check;",
            "- be written in \(lang(i.language)) (code, commands and identifiers stay in English).",
        ]
        p += riskRules(i.risk).map { "- " + $0 }
        p += [
            "- Never include secrets; refer to them as placeholders (e.g. <TENANT_ID>).",
            "",
            "Also return: 3–7 acceptance criteria (verifiable), the assumptions you made, any open questions, and a breakdown into 1–6 tasks (ABCDE letter, estimate in minutes, 2–5 verb-first steps each).",
            "Reply with ONLY this JSON (no prose before or after):",
            #"{ "title": "short title", "prompt": "the full prompt in Markdown", "criteria": [""], "assumptions": [""], "questions": [""], "tasks": [{"title": "", "abcde": "A", "estimateMin": 50, "steps": [""]}] }"#,
            "", contextBlock(i), "", "## My request", i.request,
        ]
        if !i.clarifyAnswers.isEmpty {
            p += ["", "## Answers to clarifying questions"] + i.clarifyAnswers.map { "- Q: \($0.q)\n  A: \($0.a)" }
        }
        if let prev = i.previousPrompt {
            p += ["", "## Previous version of the prompt (write a clearly improved/different version)", "```markdown", prev, "```"]
        }
        let fb = i.feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        if !fb.isEmpty { p += ["", "## My feedback", fb] }
        return p.joined(separator: "\n")
    }

    static func strings(_ v: Any?, _ max: Int) -> [String] {
        AIPlanLogic.arr(v, max).map { AIPlanLogic.str($0, 400) }.filter { !$0.isEmpty }
    }

    public static func normalizeQuestions(_ raw: [String: Any]) -> [String] { strings(raw["questions"], 6) }

    public static func normalizeCompose(_ raw: [String: Any]) -> ComposeResult {
        var r = ComposeResult()
        r.title = AIPlanLogic.str(raw["title"], 140)
        r.prompt = (raw["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        r.criteria = strings(raw["criteria"], 10)
        r.assumptions = strings(raw["assumptions"], 10)
        r.questions = strings(raw["questions"], 10)
        for case let t as [String: Any] in AIPlanLogic.arr(raw["tasks"], 8) {
            let title = AIPlanLogic.str(t["title"], 200)
            guard !title.isEmpty else { continue }
            r.tasks.append(SuggestedTask(title: title, abcde: AIPlanLogic.letter(t["abcde"]) ?? "B",
                                         estimateMin: AIPlanLogic.clampInt(t["estimateMin"], 5, 960, 50)!,
                                         steps: strings(t["steps"], 8)))
        }
        if r.title.isEmpty { r.title = String(r.prompt.split(separator: "\n").first?.prefix(80) ?? "Prompt") }
        return r
    }

    /// Text appended to every run of a saved prompt (folder + risk rules).
    public static func runRules(folder: String, risk: String, allowWrite: Bool, language: String) -> String {
        var l = ["", "---", "## Rules (from FrogFirst)",
                 "- Work only inside the project folder (\(folder)). Do not read or change anything outside it.",
                 "- Never run destructive commands (rm -rf, git reset --hard, force push, dropping data).",
                 allowWrite ? "- You may create and edit files in the folder. Keep changes focused." : "- Read-only: do NOT modify files; propose changes instead."]
        l += riskRules(risk).map { "- " + $0 }
        l.append("- Finish with a short summary: what you did, what is left, what I must check. Reply in \(lang(language)).")
        return l.joined(separator: "\n")
    }

    // MARK: templates

    /// Fills {{project}}, {{folder}}, {{task}}, {{date}}, {{request}} (unknown variables are kept).
    public static func fill(_ template: String, _ vars: [String: String]) -> String {
        var s = template
        for (k, v) in vars { s = s.replacingOccurrences(of: "{{\(k)}}", with: v) }
        return s
    }

    public static func variables(in template: String) -> [String] {
        let re = try! NSRegularExpression(pattern: #"\{\{\s*([A-Za-z_][A-Za-z0-9_]*)\s*\}\}"#)
        let ns = template as NSString
        var out: [String] = []
        for m in re.matches(in: template, range: NSRange(location: 0, length: ns.length)) {
            let v = ns.substring(with: m.range(at: 1))
            if !out.contains(v) { out.append(v) }
        }
        return out
    }

    // MARK: run summary → project log

    public static func summaryPrompt(prompt: String, output: String, diffStat: String, language: String) -> String {
        [
            "Summarise this AI work session for the project log. Be factual and short. Write in \(lang(language)).",
            "Reply with ONLY this JSON: { \"title\": \"\", \"done\": [\"\"], \"decisions\": [\"\"], \"files\": [\"\"], \"next\": [\"\"] }",
            "", "## Request given to the agent", ContextFiles.clip(prompt, 4000),
            "", "## Agent output (end)", ContextFiles.clip(String(output.suffix(12000)), 12000),
            "", "## Changed files (git diff --stat)", diffStat.isEmpty ? "(none / not a git repo)" : diffStat,
        ].joined(separator: "\n")
    }

    public static func summaryMarkdown(_ raw: [String: Any], language: String) -> (title: String, body: String) {
        let vi = language != "en"
        func section(_ name: String, _ items: [String]) -> String? {
            items.isEmpty ? nil : "**\(name)**\n" + items.map { "- \($0)" }.joined(separator: "\n")
        }
        let parts = [
            section(vi ? "Đã làm" : "Done", strings(raw["done"], 10)),
            section(vi ? "Quyết định" : "Decisions", strings(raw["decisions"], 10)),
            section(vi ? "File thay đổi" : "Files", strings(raw["files"], 20)),
            section(vi ? "Bước tiếp theo" : "Next", strings(raw["next"], 10)),
        ].compactMap { $0 }
        return (AIPlanLogic.str(raw["title"], 140), parts.joined(separator: "\n\n"))
    }

    // MARK: acceptance check

    public static func verifyPrompt(criteria: [String], output: String, diff: String, language: String) -> String {
        var l = [
            "Check whether the work below meets each acceptance criterion. You may read files in the current folder to verify; do not change anything or run commands.",
            "Write notes in \(lang(language)). Reply with ONLY this JSON: { \"passed\": true, \"results\": [{\"criterion\": \"\", \"ok\": true, \"note\": \"\"}], \"summary\": \"\" }",
            "", "## Acceptance criteria",
        ]
        l += criteria.map { "- \($0)" }
        l += ["", "## Agent output (end)", ContextFiles.clip(String(output.suffix(10000)), 10000),
              "", "## Diff", diff.isEmpty ? "(no diff available)" : ContextFiles.clip(diff, 20000)]
        return l.joined(separator: "\n")
    }

    public struct Verification: Equatable, Sendable {
        public var passed: Bool
        public var results: [(criterion: String, ok: Bool, note: String)]
        public var summary: String
        public static func == (a: Verification, b: Verification) -> Bool {
            a.passed == b.passed && a.summary == b.summary && a.results.map(\.criterion) == b.results.map(\.criterion)
                && a.results.map(\.ok) == b.results.map(\.ok)
        }
    }

    public static func normalizeVerify(_ raw: [String: Any]) -> Verification {
        var res: [(String, Bool, String)] = []
        for case let r as [String: Any] in AIPlanLogic.arr(raw["results"], 20) {
            res.append((AIPlanLogic.str(r["criterion"], 300), J.bool(r["ok"]) ?? false, AIPlanLogic.str(r["note"], 400)))
        }
        let passed = (J.bool(raw["passed"]) ?? false) && res.allSatisfy { $0.1 }
        return Verification(passed: passed, results: res.map { (criterion: $0.0, ok: $0.1, note: $0.2) }, summary: AIPlanLogic.str(raw["summary"], 800))
    }

    public static func verifyMarkdown(_ v: Verification) -> String {
        (v.results.map { "- \($0.ok ? "✅" : "❌") \($0.criterion)" + ($0.note.isEmpty ? "" : " — \($0.note)") } + ["", v.summary])
            .joined(separator: "\n")
    }

    // MARK: CLAUDE.md

    public static func claudeMdPrompt(projectName: String, notes: String, digest: String, existing: String, language: String) -> String {
        [
            "Write the content of a CLAUDE.md file for this project (it is also copied to AGENTS.md). It is read by AI coding agents at the start of every session.",
            "Include: one-paragraph overview, tech stack, how to build/test/run (only commands you can confirm from the files), folder layout, coding conventions, the rules from my notes (verbatim where important), safety rules, and what NOT to touch.",
            "Keep it under 120 lines, Markdown, written in \(lang(language)) (commands stay in English). If an existing file is given, update it and keep what is still correct.",
            "You may read files in the current folder; do not change files or run commands. Reply with ONLY the file content, no fences, no commentary.",
            "", "## Project: \(projectName)", "", "## My notes", notes.isEmpty ? "(none)" : notes,
            "", "## Existing CLAUDE.md", existing.isEmpty ? "(none)" : existing,
            "", "## Folder snapshot", digest,
        ].joined(separator: "\n")
    }

    /// Removes a surrounding ```markdown fence if the model added one.
    public static func stripFence(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            if let nl = t.firstIndex(of: "\n") { t = String(t[t.index(after: nl)...]) }
            if t.hasSuffix("```") { t = String(t.dropLast(3)) }
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    /// Simple line diff (LCS) for previews: lines prefixed with "+ ", "- " or "  ".
    public static func lineDiff(_ old: String, _ new: String) -> [String] {
        let a = old.components(separatedBy: "\n"), b = new.components(separatedBy: "\n")
        guard a.count * b.count <= 400_000 else { return b.map { "+ " + $0 } }
        var dp = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                dp[i][j] = a[i] == b[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
            }
        }
        var out: [String] = []; var i = 0, j = 0
        while i < a.count && j < b.count {
            if a[i] == b[j] { out.append("  " + a[i]); i += 1; j += 1 }
            else if dp[i + 1][j] >= dp[i][j + 1] { out.append("- " + a[i]); i += 1 }
            else { out.append("+ " + b[j]); j += 1 }
        }
        while i < a.count { out.append("- " + a[i]); i += 1 }
        while j < b.count { out.append("+ " + b[j]); j += 1 }
        return out
    }

    // MARK: chains (plan → implement → review)

    public struct ChainStep: Equatable, Sendable {
        public var name: String, agent: AgentId, allowWrite: Bool
        public init(name: String, agent: AgentId, allowWrite: Bool) { self.name = name; self.agent = agent; self.allowWrite = allowWrite }
    }

    public static func defaultChain(writer: AgentId, reviewer: AgentId) -> [ChainStep] {
        [ChainStep(name: "plan", agent: writer, allowWrite: false),
         ChainStep(name: "implement", agent: writer, allowWrite: true),
         ChainStep(name: "review", agent: reviewer, allowWrite: false),
         ChainStep(name: "fix", agent: writer, allowWrite: true)]
    }

    /// Prompt for one chain step, given the base prompt and previous step outputs.
    public static func chainStepPrompt(step: String, base: String, previous: [(step: String, output: String)], language: String) -> String {
        let prev = previous.map { "### Output of step \"\($0.step)\"\n" + ContextFiles.clip(String($0.output.suffix(8000)), 8000) }
        let instruction: String
        switch step {
        case "plan": instruction = "STEP 1 – PLAN ONLY. Read the relevant files and write a concrete implementation plan (files to change, approach, risks, tests). Do NOT change any file."
        case "implement": instruction = "STEP 2 – IMPLEMENT the plan from step 1. Keep changes focused, run the checks you can, then summarise."
        case "review": instruction = "STEP 3 – REVIEW the changes made in step 2 (read the files / git diff). List concrete problems by severity with file and line, and say whether it is ready. Do NOT change any file."
        default: instruction = "STEP 4 – FIX every problem from the review in step 3 that you agree with; explain any you reject. Then summarise."
        }
        return ([instruction, "Write explanations in \(lang(language)).", "", "## Task", base] + (prev.isEmpty ? [] : [""] + prev))
            .joined(separator: "\n")
    }

    // MARK: weekly project review

    public static func reviewPrompt(projectName: String, notes: String, openTasks: [String], doneTasks: [String], log: [String],
                                    milestones: [String], minutesThisWeek: Int, stalledDays: Int, language: String) -> String {
        func list(_ xs: [String], _ max: Int) -> [String] { xs.isEmpty ? ["(none)"] : xs.prefix(max).map { "- \($0)" } }
        var l = [
            "Review this project for my weekly check-in (Brian Tracy: focus on the vital few, eat the frog). Be honest and short. Write in \(lang(language)).",
            "Reply with ONLY this JSON: { \"status\": \"on_track|at_risk|stalled\", \"summary\": \"\", \"wins\": [\"\"], \"risks\": [\"\"], \"next\": [\"top 3 next actions, verb-first\"], \"frog\": \"the one most important next task\" }",
            "", "## Project: \(projectName)", "Minutes worked this week: \(minutesThisWeek). Days since last activity: \(stalledDays).",
            "", "## Notes", notes.isEmpty ? "(none)" : ContextFiles.clip(notes, 3000),
            "", "## Milestones",
        ]
        l += list(milestones, 20)
        l += ["", "## Open tasks"] + list(openTasks, 40)
        l += ["", "## Done this week"] + list(doneTasks, 30)
        l += ["", "## Recent log"] + list(log, 10)
        return l.joined(separator: "\n")
    }

    public static func reviewMarkdown(_ raw: [String: Any], language: String) -> (status: String, body: String, frog: String) {
        let vi = language != "en"
        let status = (raw["status"] as? String).flatMap { ["on_track", "at_risk", "stalled"].contains($0) ? $0 : nil } ?? "on_track"
        func section(_ name: String, _ items: [String]) -> String? {
            items.isEmpty ? nil : "**\(name)**\n" + items.map { "- \($0)" }.joined(separator: "\n")
        }
        let frog = AIPlanLogic.str(raw["frog"], 200)
        let body = ([AIPlanLogic.str(raw["summary"], 800)] + [
            section(vi ? "Kết quả" : "Wins", strings(raw["wins"], 6)),
            section(vi ? "Rủi ro" : "Risks", strings(raw["risks"], 6)),
            section(vi ? "Việc tiếp theo" : "Next", strings(raw["next"], 5)),
            frog.isEmpty ? nil : "🐸 " + frog,
        ].compactMap { $0 }).filter { !$0.isEmpty }.joined(separator: "\n\n")
        return (status, body, frog)
    }

    public static let builtInTemplates: [(title: String, body: String)] = [
        ("Review code", "Review the code in {{folder}} for project {{project}}: correctness, security, error handling, readability. List findings by severity with file:line and concrete fixes. Do not change files."),
        ("Viết test", "Add automated tests for {{task}} in project {{project}}. Use the existing test framework, cover edge cases, run the tests and report the results."),
        ("Cập nhật README", "Update README.md of {{project}}: what it does, requirements, setup, usage examples, troubleshooting. Keep it concise and accurate to the code."),
        ("Script PowerShell an toàn", "Write a PowerShell 7 script for: {{request}}. Requirements: SupportsShouldProcess (-WhatIf/-Confirm), parameter validation, try/catch with clear errors, transcript/log file, idempotent, comment-based help with examples. No secrets in code."),
        ("Phân tích lỗi", "Investigate this problem in {{project}}: {{request}}. Find the root cause (read the relevant files and logs), explain it, propose the minimal fix and how to verify it."),
    ]
}
