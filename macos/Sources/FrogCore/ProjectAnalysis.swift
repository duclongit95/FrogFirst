import Foundation

// Request analysis: the user types a request, the AI reads the project context, analyses it and
// returns the next tasks (ordered, with dependencies, priorities and a frog).

public struct AnalysisTask: Equatable, Sendable {
    public var title: String
    public var abcde: String
    public var impact: Int
    public var effort: Int
    public var estimateMin: Int
    public var consequence: String
    public var why: String
    public var steps: [String]
    /// 0-based indexes of earlier tasks this one depends on.
    public var dependsOn: [Int]
    public var milestone: String
    /// Who should do it: "me", "claude", "agy" or "devin".
    public var agent: String
}

public struct RelatedTask: Equatable, Sendable {
    public var title: String, note: String
}

public struct Analysis: Equatable, Sendable {
    public var summary = "", goal = ""
    public var scope: [String] = [], outOfScope: [String] = [], assumptions: [String] = []
    public var questions: [String] = [], risks: [String] = [], milestones: [String] = []
    public var related: [RelatedTask] = []
    public var tasks: [AnalysisTask] = []
    /// 0-based index of the frog task (most important next task), if any.
    public var frog: Int?
    public var firstStep = ""
    public var totalMinutes: Int { tasks.reduce(0) { $0 + $1.estimateMin } }
    public init() {}
}

public extension ProjectAI {
    static func analyzePrompt(_ i: ComposeInput, previous: String? = nil) -> String {
        var p = [
            "You are my senior project lead and planner (Brian Tracy: Eat That Frog, ABCDE, 80/20, salami slicing). I type a request for the project below.",
            "Analyse the request against the project context (you may read files in the current folder; do not change files or run commands), then plan the NEXT tasks needed to deliver it.",
            "",
            "Rules:",
            "- Restate the real goal behind the request in one sentence, then scope / out of scope, assumptions, risks and open questions (only questions whose answer would change the plan).",
            "- Do NOT duplicate open tasks that already exist: list them under \"related\" (exact title + what to do with them) and only create new tasks for what is missing.",
            "- Tasks in execution order, 2–10 tasks, each a concrete deliverable of 15–240 minutes. Use \"dependsOn\" with the 1-based numbers of earlier tasks.",
            "- ABCDE: A = must do, serious consequence if not done; B = should; C = nice; D = delegate (to an AI agent); E = eliminate. impact & effort 1–10.",
            "- \"consequence\": what happens if this task is not done. \"why\": one line on how it serves the goal.",
            "- 2–6 verb-first steps per task, each about one pomodoro.",
            "- \"agent\": \"claude\", \"agy\" or \"devin\" when an AI coding agent could do the task inside the project folder, otherwise \"me\".",
            "- \"milestone\": name of an existing milestone the task belongs to, or a new milestone name if the request needs one, or \"\".",
            "- \"frog\": the 1-based number of the single most important task to do first. \"firstStep\": the very next physical action (≤ 15 minutes).",
        ]
        p += riskRules(i.risk).map { "- " + $0 }
        p += [
            "- Write every text in \(lang(i.language)) (commands and identifiers stay in English). Never include secrets.",
            "",
            "Reply with ONLY this JSON (no prose before or after):",
            #"{ "summary": "", "goal": "", "scope": [""], "outOfScope": [""], "assumptions": [""], "risks": [""], "questions": [""], "milestones": [""], "related": [{"title": "", "note": ""}], "tasks": [{"title": "", "abcde": "A", "impact": 8, "effort": 3, "estimateMin": 50, "consequence": "", "why": "", "steps": [""], "dependsOn": [], "milestone": "", "agent": "me"}], "frog": 1, "firstStep": "" }"#,
            "", contextBlock(i), "", "## My request", i.request,
        ]
        if !i.clarifyAnswers.isEmpty {
            p += ["", "## My answers to your earlier questions"] + i.clarifyAnswers.map { "- Q: \($0.q)\n  A: \($0.a)" }
        }
        if let previous, !previous.isEmpty {
            p += ["", "## Your previous analysis (improve it using my answers/feedback; change the plan where needed)", "```json", clipJSON(previous), "```"]
        }
        let fb = i.feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        if !fb.isEmpty { p += ["", "## My feedback", fb] }
        return p.joined(separator: "\n")
    }

    private static func clipJSON(_ s: String) -> String { ContextFiles.clip(s, 12000) }

    static func agentName(_ v: Any?) -> String {
        let s = (v as? String)?.lowercased().trimmingCharacters(in: .whitespaces) ?? ""
        if s.contains("claude") { return "claude" }
        if s.contains("agy") || s.contains("antigravity") { return "agy" }
        if s.contains("devin") { return "devin" }
        return "me"
    }

    static func numbers(_ v: Any?) -> [Int] {
        AIPlanLogic.arr(v, 10).compactMap { x -> Int? in
            if let n = x as? Int { return n }
            if let d = x as? Double { return Int(d) }
            if let s = x as? String { return Int(s.trimmingCharacters(in: CharacterSet(charactersIn: "T# "))) }
            return nil
        }
    }

    static func normalizeAnalysis(_ raw: [String: Any], existingTitles: [String] = []) -> Analysis {
        var a = Analysis()
        a.summary = AIPlanLogic.str(raw["summary"], 1200)
        a.goal = AIPlanLogic.str(raw["goal"], 400)
        a.scope = strings(raw["scope"], 10)
        a.outOfScope = strings(raw["outOfScope"], 10)
        a.assumptions = strings(raw["assumptions"], 10)
        a.risks = strings(raw["risks"], 10)
        a.questions = strings(raw["questions"], 6)
        a.milestones = strings(raw["milestones"], 8)
        a.firstStep = AIPlanLogic.str(raw["firstStep"], 300)
        for case let r as [String: Any] in AIPlanLogic.arr(raw["related"], 10) {
            let t = AIPlanLogic.str(r["title"], 200)
            if !t.isEmpty { a.related.append(RelatedTask(title: t, note: AIPlanLogic.str(r["note"], 300))) }
        }
        let existing = Set(existingTitles.map { $0.lowercased().trimmingCharacters(in: .whitespaces) })
        // map original 1-based numbers → new 0-based indexes (tasks may be dropped)
        var indexMap: [Int: Int] = [:]
        var rawDeps: [[Int]] = []
        for (n, any) in AIPlanLogic.arr(raw["tasks"], 12).enumerated() {
            guard let t = any as? [String: Any] else { continue }
            let title = AIPlanLogic.str(t["title"], 200)
            guard !title.isEmpty, !existing.contains(title.lowercased()) else { continue }
            if a.tasks.contains(where: { $0.title.lowercased() == title.lowercased() }) { continue }
            indexMap[n + 1] = a.tasks.count
            rawDeps.append(numbers(t["dependsOn"]))
            a.tasks.append(AnalysisTask(
                title: title, abcde: AIPlanLogic.letter(t["abcde"]) ?? "B",
                impact: AIPlanLogic.clampInt(t["impact"], 1, 10, 5)!, effort: AIPlanLogic.clampInt(t["effort"], 1, 10, 5)!,
                estimateMin: AIPlanLogic.clampInt(t["estimateMin"], 5, 960, 50)!,
                consequence: AIPlanLogic.str(t["consequence"], 400), why: AIPlanLogic.str(t["why"], 400),
                steps: strings(t["steps"], 8), dependsOn: [],
                milestone: AIPlanLogic.str(t["milestone"], 120), agent: agentName(t["agent"])))
        }
        for i in a.tasks.indices {
            let deps = rawDeps[i].compactMap { indexMap[$0] }.filter { $0 < i }
            a.tasks[i].dependsOn = Array(Set(deps)).sorted()
        }
        if let f = AIPlanLogic.clampInt(raw["frog"], 1, 99, nil), let idx = indexMap[f] { a.frog = idx }
        if a.frog == nil, !a.tasks.isEmpty {
            a.frog = a.tasks.indices.first { a.tasks[$0].abcde == "A" } ?? 0
        }
        for m in a.tasks.map(\.milestone) where !m.isEmpty && !a.milestones.contains(m) { a.milestones.append(m) }
        return a
    }

    /// Markdown for the project log.
    static func analysisMarkdown(_ a: Analysis, request: String, language: String) -> String {
        let vi = language != "en"
        func section(_ name: String, _ items: [String]) -> String? {
            items.isEmpty ? nil : "**\(name)**\n" + items.map { "- \($0)" }.joined(separator: "\n")
        }
        let tasks = a.tasks.enumerated().map { i, t -> String in
            let deps = t.dependsOn.isEmpty ? "" : " ← " + t.dependsOn.map { "#\($0 + 1)" }.joined(separator: ", ")
            return "\(i + 1). [\(t.abcde)] \(t.title) · \(t.estimateMin)′\(a.frog == i ? " 🐸" : "")\(deps)"
        }
        return ([
            "› " + request,
            a.goal.isEmpty ? nil : (vi ? "**Mục tiêu:** " : "**Goal:** ") + a.goal,
            a.summary.isEmpty ? nil : a.summary,
            section(vi ? "Việc tiếp theo" : "Next tasks", tasks),
            a.firstStep.isEmpty ? nil : (vi ? "**Bước đầu tiên:** " : "**First step:** ") + a.firstStep,
            section(vi ? "Rủi ro" : "Risks", a.risks),
            section(vi ? "Câu hỏi mở" : "Open questions", a.questions),
        ] as [String?]).compactMap { $0 }.joined(separator: "\n\n")
    }
}

// MARK: describe a project (fill description + notes & conventions from the folder)

public extension ProjectAI {
    static func describePrompt(projectName: String, folder: String, risk: String, digest: String,
                               existingDescription: String, existingNotes: String, language: String) -> String {
        [
            "Read this project (you may read any file in the current folder; do not change files or run commands) and write two things for my project manager app. Write in \(lang(language)); commands, paths and identifiers stay in English.",
            "1. \"description\": 1–2 sentences: what the project is and who/what it is for.",
            "2. \"notes\": the project's notes & conventions in Markdown. AI agents read this before every task, so be concrete and only state what you can confirm from the files. Use these sections (skip one if nothing applies):",
            "   ## Tổng quan / Overview (purpose, current state) · ## Công nghệ / Stack (languages, frameworks, versions) · ## Build, test & chạy / Build, test & run (exact commands) · ## Cấu trúc thư mục / Layout (main folders and what they hold) · ## Quy ước / Conventions (naming, style, language of code/comments/UI, commit rules, patterns to follow) · ## An toàn / Safety (secrets, files and systems never to touch, risky operations).",
            "   Keep it under 60 lines. Never include secret values.",
            "If existing text is given, keep everything in it that is still correct (especially rules I wrote myself) and improve/complete it rather than replacing it.",
            "Reply with ONLY this JSON: { \"description\": \"\", \"notes\": \"\" }",
            "", "## Project: \(projectName)", "Folder: \(folder)", "Risk level: \(risk)",
            "", "## Existing description", existingDescription.isEmpty ? "(none)" : existingDescription,
            "", "## Existing notes & conventions", existingNotes.isEmpty ? "(none)" : existingNotes,
            "", "## Folder snapshot", digest.isEmpty ? "(not available)" : digest,
        ].joined(separator: "\n")
    }

    /// Returns (description, notes) cleaned and with secrets masked.
    static func normalizeDescribe(_ raw: [String: Any]) -> (description: String, notes: String) {
        let d = Secrets.redact(AIPlanLogic.str(raw["description"], 600)).0
        var n = (raw["notes"] as? String) ?? ""
        n = stripFence(n).trimmingCharacters(in: .whitespacesAndNewlines)
        n = Secrets.redact(ContextFiles.clip(n, 8000)).0
        return (d, n)
    }
}
