import Foundation
import Observation
import SwiftData
import FrogCore

/// AI work around projects: context, clarify → compose prompts, run them, log summaries,
/// acceptance checks, CLAUDE.md, git keep/discard, chains and weekly reviews.
@MainActor @Observable
final class ProjectBrain {
    /// What is running per project (compose, clarify, claudemd, review, context, chain…).
    private(set) var busy: [String: (what: String, agent: AgentId, since: Date)] = [:]
    private(set) var errors: [String: String] = [:]
    private(set) var redactions: [String: Int] = [:]
    /// Clarifying questions waiting for answers, per project.
    var questions: [String: [String]] = [:]
    /// Latest composed (not yet saved) result per project → PromptItem draft uid.
    var draft: [String: String] = [:]
    /// CLAUDE.md proposal per project.
    var claudeMd: [String: (old: String, new: String)] = [:]
    /// Chain progress per project.
    private(set) var chainStatus: [String: String] = [:]

    @ObservationIgnored private let store: AppStore
    @ObservationIgnored private let ai: AIRunner
    @ObservationIgnored private var weeklyTimer: Timer?

    init(store: AppStore, ai: AIRunner) {
        self.store = store
        self.ai = ai
        ai.onRunFinished = { [weak self] run in self?.runFinished(run) }
        seedTemplates()
        weeklyTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.autoWeeklyReviews() }
        }
    }

    func isBusy(_ p: ProjectItem) -> Bool { busy[p.uid] != nil }
    private func begin(_ p: ProjectItem, _ what: String, _ a: AgentId) { busy[p.uid] = (what, a, Date()); errors[p.uid] = nil }
    private func end(_ p: ProjectItem, error: String? = nil) { busy[p.uid] = nil; if let error { errors[p.uid] = error } }
    func clearError(_ p: ProjectItem) { errors[p.uid] = nil }
    func cancel(_ p: ProjectItem) { ai.cancelThink(p.uid); busy[p.uid] = nil }

    var language: String { store.settings.language }

    /// Folder of the project if it can be used as an AI working folder.
    func usableFolder(_ p: ProjectItem) -> String? {
        guard !p.folder.isEmpty, case .ok(let path) = ai.check(p.folder) else { return nil }
        return path
    }

    // MARK: context

    func input(_ p: ProjectItem, request: String, target: PromptTarget) async -> ComposeInput {
        let folder = p.folder, atts = p.attachments
        let snap = await Task.detached { ProjectContext.snapshot(folder: folder, attachments: atts) }.value
        redactions[p.uid] = snap.redactions
        var i = ComposeInput()
        i.projectName = p.name; i.description = p.details; i.folder = p.folder; i.risk = p.risk
        i.notes = Secrets.redact(p.notes).0; i.contextSummary = p.contextSummary; i.links = p.links
        i.digest = snap.digest; i.attachments = snap.attachments
        let tasks = store.all(TaskItem.self).filter { $0.projectId == p.uid && $0.parentId == nil }
        i.openTasks = tasks.filter { $0.status.isOpen }.map { "[\($0.abcde?.rawValue ?? "-")] \($0.title) (\($0.statusRaw))" }
        i.recentLog = store.all(ProjectLogItem.self).filter { $0.projectId == p.uid }.sorted { $0.createdAt > $1.createdAt }
            .prefix(10).map { "\(Day.ymd($0.createdAt)) \($0.kind): \($0.title) \(String($0.body.prefix(400)).replacingOccurrences(of: "\n", with: " "))" }
        i.milestones = store.all(MilestoneItem.self).filter { $0.projectId == p.uid }.sorted { $0.order < $1.order }
            .map { "\($0.done ? "✓" : "○") \($0.title)" + ($0.due.map { " (due \(Day.ymd($0)))" } ?? "") }
        i.request = request; i.target = target; i.language = language
        return i
    }

    /// AI summary of the project folder → contextSummary (cached, reused in every prompt).
    func refreshContext(_ p: ProjectItem, agent: AgentId) {
        begin(p, "context", agent)
        Task {
            let i = await input(p, request: "", target: .generic)
            let prompt = [
                "Summarise this project for future AI prompts in at most 25 bullet points: purpose, stack, structure, how to build/test, current state, conventions, open problems. Write in \(ProjectAI.lang(language)).",
                "You may read files in the current folder; do not change files or run commands. Reply with the Markdown bullets only.",
                "", ProjectAI.contextBlock(i),
            ].joined(separator: "\n")
            let r = await ai.think(agentId: agent, prompt: prompt, key: p.uid, cwd: usableFolder(p))
            if r.ok {
                p.contextSummary = r.output.trimmingCharacters(in: .whitespacesAndNewlines); p.contextAt = Date(); store.save(); end(p)
            } else { end(p, error: r.error + (r.hint.isEmpty ? "" : "\n" + r.hint)) }
        }
    }

    // MARK: clarify → compose

    func clarify(_ p: ProjectItem, request: String, target: PromptTarget, agent: AgentId) {
        begin(p, "clarify", agent)
        Task {
            let i = await input(p, request: request, target: target)
            let r = await ai.think(agentId: agent, prompt: ProjectAI.clarifyPrompt(i), key: p.uid, cwd: usableFolder(p))
            guard busy[p.uid] != nil else { return }
            if r.ok, let raw = try? AIPlanLogic.extractJSON(r.output) {
                let qs = ProjectAI.normalizeQuestions(raw)
                end(p)
                if qs.isEmpty { compose(p, request: request, target: target, agent: agent) } else { questions[p.uid] = qs }
            } else { end(p, error: r.ok ? "No questions JSON in the answer" : r.error + "\n" + r.hint) }
        }
    }

    /// Composes a prompt; the result is stored as a draft PromptItem (uid in `draft[project]`).
    func compose(_ p: ProjectItem, request: String, target: PromptTarget, agent: AgentId,
                 answers: [(q: String, a: String)] = [], base: PromptItem? = nil, feedback: String = "") {
        begin(p, "compose", agent)
        Task {
            var i = await input(p, request: request, target: target)
            i.clarifyAnswers = answers
            i.previousPrompt = base?.prompt
            i.feedback = feedback
            let r = await ai.think(agentId: agent, prompt: ProjectAI.composePrompt(i), key: p.uid, cwd: usableFolder(p))
            guard busy[p.uid] != nil else { return }
            guard r.ok else { end(p, error: r.error + (r.hint.isEmpty ? "" : "\n" + r.hint)); return }
            do {
                let c = ProjectAI.normalizeCompose(try AIPlanLogic.extractJSON(r.output))
                guard !c.prompt.isEmpty else { end(p, error: "The AI returned an empty prompt."); return }
                let item = PromptItem(projectId: p.uid, title: c.title)
                item.request = request; item.target = target.rawValue; item.prompt = c.prompt; item.agent = agent.rawValue
                item.criteria = c.criteria; item.assumptions = c.assumptions; item.questions = c.questions
                item.raw = r.output; item.status = "draft"
                if let base { item.parentId = base.uid; item.version = base.version + 1 }
                store.context.insert(item)
                suggested[item.uid] = c.tasks
                store.touchProject(p.uid)
                store.save()
                draft[p.uid] = item.uid
                questions[p.uid] = nil
                end(p)
            } catch { end(p, error: error.localizedDescription) }
        }
    }

    /// Suggested task breakdown per prompt uid (kept in memory until tasks are created).
    var suggested: [String: [SuggestedTask]] = [:]

    func createTasks(_ p: ProjectItem, from prompt: PromptItem, indexes: Set<Int>) -> Int {
        let list = suggested[prompt.uid] ?? []
        var n = 0
        for (i, s) in list.enumerated() where indexes.contains(i) {
            let t = store.newTask(title: s.title, goalId: p.goalId, abcde: Abcde(rawValue: s.abcde), estimateMin: s.estimateMin, projectId: p.uid)
            for step in s.steps { store.newTask(title: step, parentId: t.uid, estimateMin: store.settings.pomodoroWork) }
            n += 1
        }
        store.addLog(p.uid, kind: "note", title: "➕ \(n) task(s)", body: list.enumerated().filter { indexes.contains($0.offset) }.map { "- \($0.element.title)" }.joined(separator: "\n"))
        return n
    }

    // MARK: describe: fill description + notes from the folder

    /// Proposal waiting for approval when the fields already had text.
    var describeProposal: [String: (description: String, notes: String)] = [:]
    /// Projects already auto-described in this session (avoid retry loops).
    @ObservationIgnored private var autoDescribed: Set<String> = []

    func describe(_ p: ProjectItem, agent: AgentId) {
        begin(p, "describe", agent)
        Task {
            let i = await input(p, request: "", target: .claudeCode)
            let prompt = ProjectAI.describePrompt(projectName: p.name, folder: p.folder, risk: p.risk, digest: i.digest,
                                                  existingDescription: p.details, existingNotes: i.notes, language: language)
            let r = await ai.think(agentId: agent, prompt: prompt, key: p.uid, cwd: usableFolder(p))
            guard busy[p.uid] != nil else { return }
            guard r.ok, let raw = try? AIPlanLogic.extractJSON(r.output) else {
                end(p, error: r.ok ? "No JSON in the answer.\n\n" + String(r.output.suffix(1200)) : r.error + (r.hint.isEmpty ? "" : "\n" + r.hint)); return
            }
            let d = ProjectAI.normalizeDescribe(raw)
            guard !d.notes.isEmpty || !d.description.isEmpty else { end(p, error: "The AI returned nothing."); return }
            let empty = p.details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && p.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if empty { applyDescribe(p, d) } else { describeProposal[p.uid] = d }
            end(p)
        }
    }

    func applyDescribe(_ p: ProjectItem, _ d: (description: String, notes: String), description: Bool = true, notes: Bool = true) {
        if description && !d.description.isEmpty { p.details = d.description }
        if notes && !d.notes.isEmpty { p.notes = d.notes }
        p.updatedAt = Date()
        describeProposal[p.uid] = nil
        store.addLog(p.uid, kind: "note", title: "📝 " + (language == "en" ? "Description & conventions from the folder" : "Mô tả & quy ước từ thư mục"), body: d.description)
        store.save()
    }

    /// Fills an empty project automatically once a usable folder is set (uses the default auto AI, else any installed CLI).
    func autoDescribeIfEmpty(_ p: ProjectItem) {
        guard !autoDescribed.contains(p.uid), busy[p.uid] == nil, usableFolder(p) != nil,
              p.details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              p.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard let agent = ai.resolveAutoAgent(allowFallback: true) else { return }
        autoDescribed.insert(p.uid)
        describe(p, agent: agent)
    }

    // MARK: analyse a request → next tasks

    /// Latest analysis log uid per project while it is being shown.
    var analysisLog: [String: String] = [:]

    func analyze(_ p: ProjectItem, request: String, agent: AgentId, answers: [(q: String, a: String)] = [],
                 previous: ProjectLogItem? = nil, feedback: String = "") {
        begin(p, "analyze", agent)
        Task {
            var i = await input(p, request: request, target: .generic)
            i.clarifyAnswers = answers
            i.feedback = feedback
            let r = await ai.think(agentId: agent, prompt: ProjectAI.analyzePrompt(i, previous: previous?.raw), key: p.uid, cwd: usableFolder(p))
            guard busy[p.uid] != nil else { return }
            guard r.ok else { end(p, error: r.error + (r.hint.isEmpty ? "" : "\n" + r.hint)); return }
            do {
                let raw = try AIPlanLogic.extractJSON(r.output)
                let a = ProjectAI.normalizeAnalysis(raw, existingTitles: openTitles(p))
                guard !a.tasks.isEmpty || !a.questions.isEmpty else { end(p, error: "The AI returned no tasks."); return }
                let title = "🧭 " + String(request.split(separator: "\n").first?.prefix(80) ?? "")
                let log = store.addLog(p.uid, kind: "analysis", title: title, body: ProjectAI.analysisMarkdown(a, request: request, language: language))
                log.raw = r.output
                if let previous, previous.state != "applied" { previous.state = "superseded" }
                store.save()
                analysisLog[p.uid] = log.uid
                end(p)
            } catch { end(p, error: error.localizedDescription + "\n\n" + String(r.output.suffix(1500))) }
        }
    }

    func openTitles(_ p: ProjectItem) -> [String] {
        store.all(TaskItem.self).filter { $0.projectId == p.uid && $0.parentId == nil && $0.status.isOpen }.map(\.title)
    }

    /// Re-reads a stored analysis (without dropping tasks created from it).
    func analysis(_ log: ProjectLogItem) -> Analysis? {
        guard !log.raw.isEmpty, let raw = try? AIPlanLogic.extractJSON(log.raw) else { return nil }
        return ProjectAI.normalizeAnalysis(raw)
    }

    func deleteAnalysis(_ log: ProjectLogItem) {
        if analysisLog[log.projectId] == log.uid { analysisLog[log.projectId] = nil }
        store.context.delete(log)
        store.save()
    }

    /// Creates the picked tasks (with steps as sub-tasks), optional frog for today and missing milestones.
    @discardableResult
    func createFromAnalysis(_ p: ProjectItem, _ a: Analysis, picked: Set<Int>, frogToday: Bool, milestones: Bool, log: ProjectLogItem? = nil) -> Int {
        var made: [Int: TaskItem] = [:]
        let vi = language != "en"
        if milestones {
            let have = Set(store.all(MilestoneItem.self).filter { $0.projectId == p.uid }.map { $0.title.lowercased() })
            let needed = Set(a.tasks.enumerated().filter { picked.contains($0.offset) }.map(\.element.milestone).filter { !$0.isEmpty })
            var order = Double(have.count)
            for m in a.milestones where needed.contains(m) && !have.contains(m.lowercased()) {
                let item = MilestoneItem(projectId: p.uid, title: m); item.order = order; order += 1
                store.context.insert(item)
            }
        }
        for (i, s) in a.tasks.enumerated() where picked.contains(i) {
            let t = store.newTask(title: s.title, goalId: p.goalId, abcde: Abcde(rawValue: s.abcde), estimateMin: s.estimateMin, projectId: p.uid)
            t.impact = s.impact; t.effort = s.effort; t.consequence = s.consequence
            t.abcdeRank = i + 1
            if s.abcde == "D" { t.quadrant = .Q3 } else if s.abcde == "E" { t.quadrant = .Q4 }
            var notes: [String] = []
            if !s.why.isEmpty { notes.append(s.why) }
            let deps = s.dependsOn.compactMap { a.tasks.indices.contains($0) ? a.tasks[$0].title : nil }
            if !deps.isEmpty { notes.append((vi ? "Làm sau: " : "After: ") + deps.joined(separator: "; ")) }
            if !s.milestone.isEmpty { notes.append((vi ? "Mốc: " : "Milestone: ") + s.milestone); t.tags.append(s.milestone) }
            if s.agent != "me" { notes.append((vi ? "Gợi ý giao cho: " : "Suggested agent: ") + (AgentId(rawValue: s.agent)?.displayName ?? s.agent)) }
            t.details = notes.joined(separator: "\n")
            for step in s.steps { store.newTask(title: step, parentId: t.uid, estimateMin: store.settings.pomodoroWork) }
            made[i] = t
        }
        if frogToday, let f = a.frog, let t = made[f] { store.setFrog(t, date: Day.ymd()) }
        if let log, !made.isEmpty { log.state = "applied" }
        store.save()
        if !made.isEmpty {
            store.addLog(p.uid, kind: "note", title: "➕ \(made.count) task(s)",
                         body: made.keys.sorted().map { "- \(a.tasks[$0].title)" }.joined(separator: "\n"))
        }
        return made.count
    }

    // MARK: run a prompt

    /// Full text sent to the agent: prompt + FrogFirst rules (folder, risk, write permission).
    func runText(_ p: ProjectItem, _ prompt: PromptItem, allowWrite: Bool, folder: String) -> String {
        prompt.prompt + "\n" + ProjectAI.runRules(folder: folder, risk: p.risk, allowWrite: allowWrite, language: language)
    }

    func run(_ p: ProjectItem, _ prompt: PromptItem, agent: AgentId, allowWrite: Bool) throws -> AgentRunItem {
        let folder = PathRules.expand(p.folder, home: ProjectContext.home())
        let name = "ai/" + (Git.slug(prompt.title).isEmpty ? "run" : Git.slug(prompt.title)) + "-" + String(prompt.uid.prefix(4))
        let run = try ai.startRun(prompt: runText(p, prompt, allowWrite: allowWrite, folder: folder), agentId: agent, workdir: p.folder,
                                  allowWrite: allowWrite, projectId: p.uid, promptId: prompt.uid, branchName: allowWrite ? name : nil)
        prompt.status = "used"; prompt.lastUsedAt = Date()
        store.touchProject(p.uid)
        store.save()
        return run
    }

    // MARK: after a run: project log summary

    private func runFinished(_ run: AgentRunItem) {
        guard let pid = run.projectId, store.project(pid) != nil, !run.summarized, run.status != "cancelled" else { return }
        run.summarized = true
        store.save()
        if run.status == "failed" {
            store.addLog(pid, kind: "run", title: "✗ \(run.agentName)", body: run.error + (run.hint.isEmpty ? "" : "\n\n" + run.hint), runId: run.uid)
            return
        }
        let dir = run.workdir
        let prompt = run.prompt, output = run.output, runId = run.uid
        let runAgent = AgentId(rawValue: run.agentId)
        guard let agent = ai.resolveAutoAgent(preferring: runAgent.map { [$0] } ?? [], allowFallback: true) else {
            store.addLog(pid, kind: "run", title: run.agentName, body: String(output.suffix(1500)), runId: runId)
            return
        }
        Task {
            let stat = await Task.detached { Git.isRepo(dir) ? Git.diffStat(dir) : "" }.value
            let r = await ai.think(agentId: agent, prompt: ProjectAI.summaryPrompt(prompt: prompt, output: output, diffStat: stat, language: language),
                                   model: ai.defaultModel(for: agent), timeout: 300)
            if r.ok, let raw = try? AIPlanLogic.extractJSON(r.output) {
                let s = ProjectAI.summaryMarkdown(raw, language: language)
                store.addLog(pid, kind: "run", title: s.title.isEmpty ? run.agentName : s.title, body: s.body, runId: runId)
            } else {
                store.addLog(pid, kind: "run", title: run.agentName, body: String(output.suffix(1500)), runId: runId)
            }
        }
    }

    // MARK: acceptance check

    func verify(_ run: AgentRunItem, criteria: [String], agent: AgentId) async -> String {
        let dir = run.workdir
        let diff = await Task.detached { Git.isRepo(dir) ? Git.diff(dir) : "" }.value
        let r = await ai.think(agentId: agent, prompt: ProjectAI.verifyPrompt(criteria: criteria, output: run.output, diff: diff, language: language),
                               timeout: 900, key: "verify-" + run.uid, cwd: dir)
        guard r.ok, let raw = try? AIPlanLogic.extractJSON(r.output) else { return "❌ " + r.error + "\n" + r.hint }
        let v = ProjectAI.normalizeVerify(raw)
        let md = (v.passed ? "✅ **PASS**\n\n" : "❌ **FAIL**\n\n") + ProjectAI.verifyMarkdown(v)
        run.verifyResult = md
        if let pid = run.projectId { store.addLog(pid, kind: "review", title: v.passed ? "✅ Acceptance check" : "❌ Acceptance check", body: md, runId: run.uid) }
        store.save()
        return md
    }

    // MARK: git keep / discard

    func keep(_ run: AgentRunItem, message: String) -> String {
        let r = Git.commitAll(run.workdir, message: message)
        if r.code == 0 {
            run.gitOutcome = "kept"
            if let pid = run.projectId { store.addLog(pid, kind: "commit", title: "✓ \(message)", body: "Branch `\(run.branch.isEmpty ? Git.branch(run.workdir) : run.branch)`", runId: run.uid) }
            store.save()
        }
        return r.out
    }

    func discard(_ run: AgentRunItem) -> String {
        let r = Git.discard(run.workdir, aiBranch: run.branch, previous: run.baseBranch)
        if r.code == 0 {
            run.gitOutcome = "discarded"
            if let pid = run.projectId { store.addLog(pid, kind: "commit", title: "↩︎ Discarded AI changes", body: "Branch `\(run.branch)` deleted.", runId: run.uid) }
            store.save()
        }
        return r.out
    }

    // MARK: CLAUDE.md

    func proposeClaudeMd(_ p: ProjectItem, agent: AgentId) {
        guard let folder = usableFolder(p) else { errors[p.uid] = "Folder is missing or not allowed."; return }
        begin(p, "claudemd", agent)
        Task {
            let existing = (try? String(contentsOfFile: folder + "/CLAUDE.md", encoding: .utf8)) ?? ""
            let i = await input(p, request: "", target: .claudeCode)
            let prompt = ProjectAI.claudeMdPrompt(projectName: p.name, notes: i.notes, digest: i.digest, existing: existing, language: language)
            let r = await ai.think(agentId: agent, prompt: prompt, key: p.uid, cwd: folder)
            guard busy[p.uid] != nil else { return }
            if r.ok {
                claudeMd[p.uid] = (existing, Secrets.redact(ProjectAI.stripFence(r.output)).0); end(p)
            } else { end(p, error: r.error + "\n" + r.hint) }
        }
    }

    func writeClaudeMd(_ p: ProjectItem, alsoAgents: Bool) -> String? {
        guard let folder = usableFolder(p), let c = claudeMd[p.uid] else { errors[p.uid] = "Folder is missing or not allowed."; return "Folder" }
        do {
            try c.new.write(toFile: folder + "/CLAUDE.md", atomically: true, encoding: .utf8)
            if alsoAgents { try c.new.write(toFile: folder + "/AGENTS.md", atomically: true, encoding: .utf8) }
            claudeMd[p.uid] = nil
            store.addLog(p.uid, kind: "note", title: "📝 CLAUDE.md" + (alsoAgents ? " + AGENTS.md" : ""), body: "Updated from the project notes.")
            return nil
        } catch { errors[p.uid] = error.localizedDescription; return error.localizedDescription }
    }

    // MARK: chain: plan → implement → review → fix

    func runChain(_ p: ProjectItem, _ prompt: PromptItem, writer: AgentId, reviewer: AgentId) {
        guard let folder = usableFolder(p) else { errors[p.uid] = "Folder is missing or not allowed."; return }
        let steps = ProjectAI.defaultChain(writer: writer, reviewer: reviewer)
        let base = prompt.prompt
        begin(p, "chain", writer)
        Task {
            var outputs: [(step: String, output: String)] = []
            let branch = "ai/" + (Git.slug(prompt.title).isEmpty ? "chain" : Git.slug(prompt.title)) + "-" + String(prompt.uid.prefix(4))
            for (n, step) in steps.enumerated() {
                guard busy[p.uid] != nil else { return }
                chainStatus[p.uid] = "\(n + 1)/\(steps.count) · \(step.name) · \(step.agent.displayName)"
                let text = ProjectAI.chainStepPrompt(step: step.name, base: base, previous: outputs, language: language)
                    + "\n" + ProjectAI.runRules(folder: folder, risk: p.risk, allowWrite: step.allowWrite, language: language)
                let run: AgentRunItem
                do {
                    run = try ai.startRun(prompt: text, agentId: step.agent, workdir: p.folder, allowWrite: step.allowWrite,
                                          projectId: p.uid, promptId: prompt.uid, branchName: (n == 1) ? branch : nil)
                } catch { end(p, error: (error as? DelegateError)?.message ?? error.localizedDescription); chainStatus[p.uid] = nil; return }
                // wait for the run to finish
                while true {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard let r = ai.runItem(run.uid) else { break }
                    if ["completed", "failed", "cancelled"].contains(r.status) { break }
                    if busy[p.uid] == nil { ai.cancel(run.uid); return }
                }
                guard let r = ai.runItem(run.uid), r.status == "completed" else {
                    end(p, error: "Chain stopped at step \(step.name)."); chainStatus[p.uid] = nil; return
                }
                outputs.append((step.name, r.output))
            }
            prompt.status = "used"; prompt.lastUsedAt = Date(); store.save()
            chainStatus[p.uid] = nil
            end(p)
        }
    }

    // MARK: weekly review / health

    func review(_ p: ProjectItem, agent: AgentId) {
        begin(p, "review", agent)
        Task {
            let tasks = store.all(TaskItem.self).filter { $0.projectId == p.uid && $0.parentId == nil }
            let weekAgo = Date().addingTimeInterval(-7 * 86400)
            let ids = Set(store.all(TaskItem.self).filter { $0.projectId == p.uid }.map(\.uid))
            let minutes = Int(store.all(TimeLogItem.self).filter { $0.start > weekAgo && $0.taskId.map(ids.contains) == true }
                .reduce(0.0) { $0 + Reports.logMinutes(start: $1.start, end: $1.end) }.rounded())
            let logs = store.all(ProjectLogItem.self).filter { $0.projectId == p.uid }.sorted { $0.createdAt > $1.createdAt }
            let prompt = ProjectAI.reviewPrompt(
                projectName: p.name, notes: Secrets.redact(p.notes).0,
                openTasks: tasks.filter { $0.status.isOpen }.map { "[\($0.abcde?.rawValue ?? "-")] \($0.title)" },
                doneTasks: tasks.filter { $0.status == .done && ($0.completedAt ?? .distantPast) > weekAgo }.map(\.title),
                log: logs.prefix(10).map { "\($0.kind): \($0.title) \(String($0.body.prefix(300)))" },
                milestones: store.all(MilestoneItem.self).filter { $0.projectId == p.uid }.map { "\($0.done ? "✓" : "○") \($0.title)" },
                minutesThisWeek: minutes, stalledDays: stalledDays(p), language: language)
            let r = await ai.think(agentId: agent, prompt: prompt, timeout: 600, key: p.uid)
            guard busy[p.uid] != nil else { return }
            if r.ok, let raw = try? AIPlanLogic.extractJSON(r.output) {
                let rev = ProjectAI.reviewMarkdown(raw, language: language)
                store.addLog(p.uid, kind: "review", title: "📋 " + (L10n(language: language).t("plan.status.\(rev.status)")), body: rev.body)
                p.lastReviewAt = Date(); store.save()
                end(p)
            } else { end(p, error: r.ok ? "No review JSON" : r.error + "\n" + r.hint) }
        }
    }

    /// Mondays: review active projects not reviewed in the last 6 days (uses the default auto AI, one at a time).
    private func autoWeeklyReviews() {
        guard Day.calendar.component(.weekday, from: Date()) == 2, HM.minutesOfDay(Date()) >= 8 * 60,
              let agent = ai.resolveAutoAgent(allowFallback: false) else { return }
        let due = store.all(ProjectItem.self).filter {
            $0.status == "active" && ($0.lastReviewAt.map { Date().timeIntervalSince($0) > 6 * 86400 } ?? true) && busy[$0.uid] == nil
        }
        if let p = due.first { review(p, agent: agent) }
    }

    // MARK: templates

    private func seedTemplates() {
        let key = "templatesSeeded"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        for t in ProjectAI.builtInTemplates {
            let item = PromptItem(projectId: nil, title: t.title)
            item.prompt = t.body; item.isTemplate = true; item.status = "saved"; item.target = "generic"
            store.context.insert(item)
        }
        store.save()
        UserDefaults.standard.set(true, forKey: key)
    }

    // MARK: quick capture

    func capture(_ text: String, projectId: String) {
        guard let p = store.project(projectId) else { return }
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        p.inbox.append(s)
        store.addLog(p.uid, kind: "capture", title: "📥", body: s)
    }
}
