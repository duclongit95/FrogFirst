import Foundation
import AppKit
import Observation
import SwiftData
import FrogCore

/// A detected AI on this Mac.
struct AgentInfo: Identifiable, Equatable {
    let id: AgentId
    var path: String?
    var version: String?
    var help = ""
    var installed: Bool { path != nil }
    var available: Bool { installed }
    var install: String {
        switch id {
        case .claude: return "npm i -g @anthropic-ai/claude-code   # rồi: claude → /login"
        case .agy: return "Cài Google Antigravity, rồi bật lệnh `agy` (agy install)"
        case .devin: return "https://docs.devin.ai/cli   # rồi: devin auth login"
        case .antigravity: return "https://antigravity.google/"
        }
    }
    var noteKey: String { "aiNote.\(id.rawValue)" }
}

enum DelegateError: Error, Equatable {
    case outsideRoots(workdir: String, allowable: [String])
    case denied(String)
    case missing(String)
    case required
    case unavailable
    var message: String {
        switch self {
        case .outsideRoots(let w, _): return w
        case .denied(let r): return "⛔ \(r)"
        case .missing(let p): return "Folder does not exist: \(p)"
        case .required: return "A working folder is required."
        case .unavailable: return "AI not available."
        }
    }
}

/// Result of a non-interactive "think" run (plans, suggestions, ideas, checks).
struct ThinkResult: Sendable {
    var output: String
    var error: String
    var hint: String
    var ok: Bool
    var ms: Int
}

/// Thread-safe output buffer that keeps only the last `limit` bytes.
final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let limit: Int
    private(set) var dirty = false
    init(limit: Int = 512 * 1024) { self.limit = limit }
    func append(_ d: Data) {
        lock.lock(); data.append(d)
        if data.count > limit { data.removeFirst(data.count - limit) }
        dirty = true; lock.unlock()
    }
    func take() -> String? {
        lock.lock(); defer { lock.unlock() }
        guard dirty else { return nil }
        dirty = false
        return String(decoding: data, as: UTF8.self)
    }
    var text: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data, as: UTF8.self) }
}

/// Starts processes in their own process group (via perl setsid) so cancel can kill the whole tree.
final class CLIProcess: @unchecked Sendable {
    let process = Process()
    let buffer = OutputBuffer()
    private(set) var timedOut = false
    private var timeoutItem: DispatchWorkItem?

    init(cmd: String, args: [String], cwd: String, env: [String: String]) {
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", "use POSIX qw(setsid); setsid(); exec @ARGV or die \"exec failed: $!\\n\";", cmd] + args
        process.currentDirectoryURL = URL(fileURLWithPath: cwd)
        process.environment = env
    }

    func run(stdin: String?, timeout: TimeInterval, onExit: @escaping @Sendable (Int32) -> Void) throws {
        let out = Pipe()
        process.standardOutput = out
        process.standardError = out
        let input = Pipe()
        process.standardInput = input
        out.fileHandleForReading.readabilityHandler = { [buffer] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { buffer.append(d) }
        }
        process.terminationHandler = { [weak self] p in
            self?.timeoutItem?.cancel()
            // drain what is left
            let rest = out.fileHandleForReading.readDataToEndOfFile()
            if !rest.isEmpty { self?.buffer.append(rest) }
            onExit(p.terminationStatus)
        }
        try process.run()
        if let stdin { input.fileHandleForWriting.write(Data(stdin.utf8)) }
        try? input.fileHandleForWriting.close()
        let item = DispatchWorkItem { [weak self] in self?.timedOut = true; self?.kill() }
        timeoutItem = item
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: item)
    }

    func kill() {
        let pid = process.processIdentifier
        guard pid > 0, process.isRunning else { return }
        Darwin.kill(-pid, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if self.process.isRunning { Darwin.kill(-pid, SIGKILL) } }
    }
}

@MainActor @Observable
final class AIRunner {
    private(set) var agents: [AgentInfo] = AgentId.allCases.map { AgentInfo(id: $0) }
    private(set) var scannedAt: Date?
    private(set) var scanning = false
    /// Model ids the signed-in Devin account offers (empty = not known yet).
    private(set) var devinModels: [String] = []
    /// Live process per AgentRunItem uid.
    @ObservationIgnored private var live: [String: CLIProcess] = [:]
    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var watchers: [String: Timer] = [:]
    @ObservationIgnored private var flushTimer: Timer?
    @ObservationIgnored private let store: AppStore
    /// Called when a run ends (completed / failed / cancelled), e.g. to write the project log.
    @ObservationIgnored var onRunFinished: ((AgentRunItem) -> Void)?
    static let maxConcurrent = 3
    static let timeout: TimeInterval = 60 * 60

    init(store: AppStore) {
        self.store = store
        // runs cannot survive an app restart
        for r in store.all(AgentRunItem.self) where ["queued", "running"].contains(r.status) {
            r.status = "cancelled"; r.error = "App was closed while the run was active."; r.endedAt = Date()
            if let tid = r.taskId, let t = store.task(tid), t.status == .ai_running { t.status = .todo }
        }
        store.save()
        flushTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        }
        Task { await scan() }
    }

    var home: String { FileManager.default.homeDirectoryForCurrentUser.path }

    func agent(_ id: AgentId) -> AgentInfo { agents.first { $0.id == id } ?? AgentInfo(id: id) }

    /// Default configured model for an agent (nil when blank or not configurable).
    func defaultModel(for agentId: AgentId) -> String? {
        let raw: String
        switch agentId {
        case .claude: raw = store.settings.aiPlanModel
        case .devin: return devinModel
        case .agy, .antigravity: return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Devin model id used for every run (SWE-2.1 Max unless changed in Settings).
    var devinModel: String { DevinModels.resolve(store.settings.devinModel, available: devinModels) }

    /// Configured default CLI agent for automatic tasks (falls back to Claude if invalid).
    var preferredAutoAgent: AgentId {
        if let a = AgentId(rawValue: store.settings.aiAutoAgent), a.isCLI { return a }
        return .claude
    }

    /// Resolves an available CLI agent starting from `preferredAutoAgent`.
    /// When `allowFallback` is true, tries `preferring` next and then any other installed CLI.
    func resolveAutoAgent(preferring extra: [AgentId] = [], allowFallback: Bool = true) -> AgentId? {
        let primary = preferredAutoAgent
        if agent(primary).available { return primary }
        guard allowFallback else { return nil }
        var seen: Set<AgentId> = [primary]
        let candidates = (extra + [.claude, .agy, .devin]).filter { $0.isCLI && seen.insert($0).inserted }
        return candidates.first { agent($0).available }
    }

    private func usesStdin(_ agentId: AgentId) -> Bool {
        agentId == .claude
    }

    // MARK: environment

    /// PATH for child processes: the login shell's PATH (captured once) plus common install locations.
    @ObservationIgnored private var cachedPath: String?
    nonisolated static func loginShellPath() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-ilc", "printf '__P__%s__P__' \"$PATH\""]
        let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let deadline = Date().addingTimeInterval(5)
        while p.isRunning && Date() < deadline { usleep(50_000) }
        if p.isRunning { p.terminate(); return nil }
        let s = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard let a = s.range(of: "__P__"), let b = s.range(of: "__P__", range: a.upperBound..<s.endIndex) else { return nil }
        return String(s[a.upperBound..<b.lowerBound])
    }

    var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let h = home
        let extra = ["\(h)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(h)/.npm-global/bin", "\(h)/.bun/bin",
                     "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var parts = (cachedPath ?? env["PATH"] ?? "").split(separator: ":").map(String.init)
        for e in extra where !parts.contains(e) { parts.append(e) }
        env["PATH"] = parts.joined(separator: ":")
        env["HOME"] = h
        env["NO_COLOR"] = "1"
        return env
    }

    // MARK: detection

    func scan() async {
        scanning = true
        if cachedPath == nil { cachedPath = await Task.detached { AIRunner.loginShellPath() }.value }
        let env = environment
        let h = home
        let found = await Task.detached { () -> [AgentInfo] in
            var list: [AgentInfo] = []
            for id in [AgentId.claude, .agy, .devin] {
                var a = AgentInfo(id: id)
                let bin = id.rawValue
                for dir in (env["PATH"] ?? "").split(separator: ":") {
                    let p = "\(dir)/\(bin)"
                    if FileManager.default.isExecutableFile(atPath: p) { a.path = p; break }
                }
                if let p = a.path {
                    a.version = AIRunner.quick(p, ["--version"], env: env).split(separator: "\n").first.map { String($0.prefix(80)) }
                    a.help = AIRunner.quick(p, ["--help"], env: env)
                }
                list.append(a)
            }
            var ide = AgentInfo(id: .antigravity)
            for dir in ["/Applications", "\(h)/Applications"] where ide.path == nil {
                let p = "\(dir)/Antigravity.app"
                if FileManager.default.fileExists(atPath: p) { ide.path = p }
            }
            list.append(ide)
            return list
        }.value
        agents = found
        scannedAt = Date()
        scanning = false
        if let devin = agent(.devin).path {
            // needs the network, so it runs after the AIs are already usable
            let text = await Task.detached { AIRunner.quick(devin, DevinModels.listArgs, env: env) }.value
            let ids = DevinModels.parse(text)
            if ids.contains(where: { $0.hasPrefix("swe-") }) { devinModels = ids }
        }
    }

    nonisolated static func quick(_ path: String, _ args: [String], env: [String: String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.environment = env
        p.currentDirectoryURL = AppStore.supportDir
        let out = Pipe(), err = Pipe()
        p.standardOutput = out; p.standardError = err
        p.standardInput = FileHandle.nullDevice
        let outBuf = OutputBuffer(), errBuf = OutputBuffer()
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { outBuf.append(d) }
        }
        err.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { errBuf.append(d) }
        }
        guard (try? p.run()) != nil else {
            out.fileHandleForReading.readabilityHandler = nil
            err.fileHandleForReading.readabilityHandler = nil
            return ""
        }
        let deadline = Date().addingTimeInterval(10)
        while p.isRunning && Date() < deadline { usleep(50_000) }
        let timedOut = p.isRunning
        if timedOut { p.terminate() }
        out.fileHandleForReading.readabilityHandler = nil
        err.fileHandleForReading.readabilityHandler = nil
        if !timedOut {
            let restOut = out.fileHandleForReading.readDataToEndOfFile()
            if !restOut.isEmpty { outBuf.append(restOut) }
            let restErr = err.fileHandleForReading.readDataToEndOfFile()
            if !restErr.isEmpty { errBuf.append(restErr) }
        }
        let stdout = outBuf.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return stdout.isEmpty ? errBuf.text.trimmingCharacters(in: .whitespacesAndNewlines) : stdout
    }

    // MARK: allowed folders

    var roots: [String] { store.settings.allowedRoots }

    func addRoot(_ raw: String) -> String? {
        let p = PathRules.expand(raw, home: home)
        guard PathRules.deniedReason(p, home: home) == nil else { return nil }
        if !store.settings.allowedRoots.map({ PathRules.expand($0, home: home) }).contains(p) {
            store.settings.allowedRoots.append(abbreviate(p))
        }
        return p
    }

    func removeRoot(_ raw: String) { store.settings.allowedRoots.removeAll { $0 == raw } }

    func abbreviate(_ p: String) -> String { p.hasPrefix(home + "/") ? "~" + p.dropFirst(home.count) : p }

    func check(_ workdir: String) -> WorkdirCheck {
        PathRules.check(workdir, roots: roots, home: home) { p in
            var dir: ObjCBool = false
            return FileManager.default.fileExists(atPath: p, isDirectory: &dir) && dir.boolValue
        }
    }

    /// Folder picker; the chosen folder becomes allowed.
    func pickFolder(start: String?) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "OK"
        panel.message = "FrogFirst – chọn thư mục làm việc cho AI"
        if let start { panel.directoryURL = URL(fileURLWithPath: PathRules.expand(start, home: home)) }
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return addRoot(url.path).map(abbreviate)
    }

    // MARK: delegate

    /// Validates, saves an AgentRun and starts it. Folder problems throw and are NOT saved as runs.
    @discardableResult
    func delegate(task: TaskItem, agentId: AgentId, workdir rawWorkdir: String, allowWrite: Bool, note: String) throws -> AgentRunItem {
        let a = agent(agentId)
        guard a.available else { throw DelegateError.unavailable }
        let workdir: String
        switch check(rawWorkdir) {
        case .ok(let p): workdir = p
        case .outside(let w, let allow): throw DelegateError.outsideRoots(workdir: w, allowable: allow)
        case .denied(_, let r): throw DelegateError.denied(r)
        case .missing(let p): throw DelegateError.missing(p)
        case .required: throw DelegateError.required
        }
        let goal = task.goalId.flatMap { gid in store.all(GoalItem.self).first { $0.uid == gid } }
        var input = DelegateInput(title: task.title)
        input.description = task.details; input.consequence = task.consequence
        input.keyArea = task.keyArea.isEmpty ? (goal?.keyArea ?? "") : task.keyArea
        input.abcde = task.abcde; input.dueDate = task.dueDate
        input.goalTitle = goal?.title; input.goalDescription = goal?.details ?? ""
        let steps = store.all(TaskItem.self).filter { $0.parentId == task.uid && $0.status.isOpen }.sorted { $0.order < $1.order }
        input.steps = steps.map(\.title)
        input.note = note; input.language = store.settings.language; input.allowWrite = allowWrite; input.workdir = workdir
        if let p = store.project(task.projectId) {
            input.projectName = p.name; input.projectNotes = Secrets.redact(p.notes).0; input.projectRisk = p.risk
        }

        let run = makeRun(prompt: AIPrompt.delegate(input), agentId: agentId, workdir: workdir, allowWrite: allowWrite,
                          taskId: task.uid, projectId: task.projectId, promptId: nil)
        run.stepIds = steps.map(\.uid)
        // write runs in a git repo work on their own ai/… branch (keep / discard afterwards)
        if allowWrite, agentId.isCLI, Git.isRepo(workdir) {
            let slug = Git.slug(task.title)
            let name = "ai/" + (slug.isEmpty ? "task" : slug) + "-" + String(run.uid.prefix(4))
            if let prev = Git.startBranch(workdir, name: name) { run.branch = name; run.baseBranch = prev }
            else { run.gitNote = "dirty" }
        }

        task.workdir = abbreviate(workdir)
        var recent = store.settings.recentWorkdirs.filter { $0 != task.workdir }
        recent.insert(task.workdir, at: 0)
        store.settings.recentWorkdirs = Array(recent.prefix(8))
        task.status = .ai_running
        task.abcde = .D
        task.quadrant = .Q3
        task.updatedAt = Date()
        store.save()
        launch(run)
        return run
    }

    /// Runs a ready-made prompt (e.g. from the project prompt library) in a folder.
    /// Folder problems throw and are not saved as runs. With `gitBranch`, a write run works on a new `ai/…` branch.
    @discardableResult
    func startRun(prompt: String, agentId: AgentId, workdir raw: String, allowWrite: Bool, taskId: String? = nil,
                  projectId: String? = nil, promptId: String? = nil, branchName: String? = nil) throws -> AgentRunItem {
        guard agent(agentId).available else { throw DelegateError.unavailable }
        let workdir: String
        switch check(raw) {
        case .ok(let p): workdir = p
        case .outside(let w, let allow): throw DelegateError.outsideRoots(workdir: w, allowable: allow)
        case .denied(_, let r): throw DelegateError.denied(r)
        case .missing(let p): throw DelegateError.missing(p)
        case .required: throw DelegateError.required
        }
        let run = makeRun(prompt: prompt, agentId: agentId, workdir: workdir, allowWrite: allowWrite,
                          taskId: taskId, projectId: projectId, promptId: promptId)
        if allowWrite, agentId.isCLI, let name = branchName, let prev = Git.startBranch(workdir, name: name) {
            run.branch = name; run.baseBranch = prev
        }
        store.save()
        launch(run)
        return run
    }

    private func makeRun(prompt: String, agentId: AgentId, workdir: String, allowWrite: Bool, taskId: String?,
                         projectId: String?, promptId: String?) -> AgentRunItem {
        let run = AgentRunItem(taskId: taskId, agentId: agentId.rawValue) // id created before anything starts
        run.projectId = projectId
        run.promptId = promptId
        run.agentName = agentId.displayName
        run.mode = agentId.isCLI ? "auto" : "handoff"
        run.allowWrite = allowWrite
        run.workdir = workdir
        run.prompt = prompt
        run.status = "queued"
        store.context.insert(run)
        return run
    }

    private func launch(_ run: AgentRunItem) {
        if run.agentId == AgentId.antigravity.rawValue { startHandoff(run) } else { queue.append(run.uid); pump() }
    }

    func runItem(_ uid: String) -> AgentRunItem? {
        try? store.context.fetch(FetchDescriptor<AgentRunItem>(predicate: #Predicate { $0.uid == uid })).first
    }

    private func pump() {
        while live.count < Self.maxConcurrent, !queue.isEmpty {
            let id = queue.removeFirst()
            guard let run = runItem(id), run.status == "queued" else { continue }
            start(run)
        }
    }

    private func start(_ run: AgentRunItem) {
        guard let agentId = AgentId(rawValue: run.agentId), let path = agent(agentId).path else {
            finish(run.uid, status: "failed", error: "AI not available", output: nil); return
        }
        var taskFile: String?
        if agentId.usesTaskFile {
            do { taskFile = try writeTaskFile(run) } catch {
                finish(run.uid, status: "failed", error: error.localizedDescription, output: nil); return
            }
        }
        let args = CLIArgs.build(agent: agentId, allowWrite: run.allowWrite, model: defaultModel(for: agentId),
                                 plan: false, taskFile: taskFile, help: agent(agentId).help)
        guard let launch = command(agentId, path: path, args: args, workdir: run.workdir) else {
            finish(run.uid, status: "failed", error: "sandbox-exec not found: Antigravity CLI is only run inside a sandbox.", output: nil); return
        }
        let proc = CLIProcess(cmd: launch.cmd, args: launch.args, cwd: run.workdir, env: environment)
        let uid = run.uid
        do {
            try proc.run(stdin: usesStdin(agentId) ? run.prompt : nil, timeout: Self.timeout) { [weak self] code in
                Task { @MainActor in self?.exited(uid, code: code) }
            }
        } catch {
            finish(uid, status: "failed", error: error.localizedDescription, output: nil); return
        }
        live[uid] = proc
        run.status = "running"
        run.startedAt = Date()
        store.save()
    }

    /// Antigravity CLI always runs inside the macOS sandbox (writes only in the working folder); nil when sandbox-exec is missing.
    /// Claude and Devin use their own permission flags and skip Sandbox.wrap.
    private func command(_ agentId: AgentId, path: String, args: [String], workdir: String) -> (cmd: String, args: [String])? {
        guard agentId == .agy else { return (path, args) }
        guard FileManager.default.isExecutableFile(atPath: Sandbox.exec) else { return nil }
        let real = URL(fileURLWithPath: workdir).resolvingSymlinksInPath().path
        return Sandbox.wrap(cmd: path, args: args, workdir: real, home: home)
    }

    private func writeTaskFile(_ run: AgentRunItem) throws -> String {
        let rel = ".frogfirst/tasks/\(run.uid).md"
        let url = URL(fileURLWithPath: run.workdir).appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try run.prompt.write(to: url, atomically: true, encoding: .utf8)
        return rel
    }

    private func exited(_ uid: String, code: Int32) {
        guard let proc = live.removeValue(forKey: uid) else { return }
        let out = proc.buffer.text
        guard let run = runItem(uid) else { pump(); return }
        if run.status == "cancelled" {
            run.output = out; store.save()
        } else if proc.timedOut {
            finish(uid, status: "failed", error: "Timeout after \(Int(Self.timeout / 60)) min\n" + AIHints.exitError(code: code, output: out), output: out)
        } else if code == 0, let a = AgentId(rawValue: run.agentId), let error = AIHints.emptyAnswerError(agent: a, output: out) {
            finish(uid, status: "failed", error: error, output: out)
        } else if code == 0 {
            finish(uid, status: "completed", error: "", output: out)
        } else {
            finish(uid, status: "failed", error: AIHints.exitError(code: code, output: out), output: out)
        }
        pump()
    }

    private func finish(_ uid: String, status: String, error: String, output: String?) {
        guard let run = runItem(uid) else { return }
        run.status = status
        run.error = error
        if let output { run.output = output }
        if status == "failed", let a = AgentId(rawValue: run.agentId) { run.hint = AIHints.hint(agent: a, text: error + "\n" + run.output) }
        run.endedAt = Date()
        watchers.removeValue(forKey: uid)?.invalidate()
        if let tid = run.taskId, let t = store.task(tid), t.status == .ai_running {
            t.status = status == "completed" ? .review : .todo
            t.updatedAt = Date()
        }
        if status == "completed", !run.stepIds.isEmpty,
           let done = AIPrompt.stepsDone(in: run.output, count: run.stepIds.count) {
            run.stepsDoneIds = done.map { run.stepIds[$0] }
            for id in run.stepsDoneIds { if let s = store.task(id), s.status.isOpen { s.status = .done; s.completedAt = Date(); s.updatedAt = Date() } }
        }
        store.save()
        store.revision += 1
        onRunFinished?(run)
    }

    func cancel(_ uid: String) {
        guard runItem(uid) != nil else { return }
        queue.removeAll { $0 == uid }
        if let p = live[uid] { p.kill() }
        finish(uid, status: "cancelled", error: "", output: live[uid]?.buffer.text)
    }

    private func flush() {
        for (uid, proc) in live {
            if let text = proc.buffer.take(), let run = runItem(uid) { run.output = text }
        }
    }

    // MARK: Antigravity IDE handoff

    private func startHandoff(_ run: AgentRunItem) {
        do {
            let rel = try writeTaskFile(run)
            let taskURL = URL(fileURLWithPath: run.workdir).appendingPathComponent(rel)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(run.prompt, forType: .string)
            if let app = agent(.antigravity).path {
                NSWorkspace.shared.open([URL(fileURLWithPath: run.workdir), taskURL], withApplicationAt: URL(fileURLWithPath: app),
                                        configuration: NSWorkspace.OpenConfiguration())
            }
            run.status = "handoff"
            run.startedAt = Date()
            run.output = "Task file: \(rel)\nWrite the answer to \(rel.replacingOccurrences(of: ".md", with: ".result.md")) or paste it here."
            store.save()
            let resultURL = taskURL.deletingPathExtension().appendingPathExtension("result.md")
            let uid = run.uid
            watchers[uid] = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    if let text = try? String(contentsOf: resultURL, encoding: .utf8), !text.isEmpty {
                        self?.submitResult(uid, text: text)
                    }
                }
            }
        } catch {
            finish(run.uid, status: "failed", error: error.localizedDescription, output: nil)
        }
    }

    /// Semi-automatic runs: the user pastes the answer.
    func submitResult(_ uid: String, text: String) {
        finish(uid, status: "completed", error: "", output: text)
    }

    // MARK: think (read-only, empty folder) – used by plans, suggestions, ideas and the CLI check

    @ObservationIgnored private var thinking: [String: CLIProcess] = [:]

    /// Kills a running think started with `key`.
    func cancelThink(_ key: String) { thinking[key]?.kill() }

    func think(agentId: AgentId, prompt: String, model: String? = nil, timeout: TimeInterval = 15 * 60, key: String? = nil,
               cwd: String? = nil) async -> ThinkResult {
        let started = Date()
        guard agentId.isCLI, let path = agent(agentId).path else {
            return ThinkResult(output: "", error: "\(agentId.displayName) is not available on this Mac", hint: "", ok: false, ms: 0)
        }
        let dir = cwd.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? AppStore.supportDir.appendingPathComponent("plans", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var taskFile: String?
        if agentId.usesTaskFile {
            let rel = ".frogfirst/tasks/think-\(UUID().uuidString.prefix(8)).md"
            let url = dir.appendingPathComponent(rel)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? prompt.write(to: url, atomically: true, encoding: .utf8)
            taskFile = rel
        }
        defer {
            if let taskFile { try? FileManager.default.removeItem(at: dir.appendingPathComponent(taskFile)) }
        }
        let resolvedModel = model.flatMap {
            let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        } ?? defaultModel(for: agentId)
        let args = CLIArgs.build(agent: agentId, allowWrite: false, model: resolvedModel, plan: true, taskFile: taskFile,
                                 help: agent(agentId).help)
        guard let launch = command(agentId, path: path, args: args, workdir: dir.path) else {
            return ThinkResult(output: "", error: "sandbox-exec not found: Antigravity CLI is only run inside a sandbox.", hint: "", ok: false, ms: 0)
        }
        let proc = CLIProcess(cmd: launch.cmd, args: launch.args, cwd: dir.path, env: environment)
        if let key { thinking[key] = proc }
        defer { if let key { thinking[key] = nil } }
        let code: Int32 = await withCheckedContinuation { cont in
            do {
                try proc.run(stdin: usesStdin(agentId) ? prompt : nil, timeout: timeout) { cont.resume(returning: $0) }
            } catch {
                proc.buffer.append(Data(error.localizedDescription.utf8))
                cont.resume(returning: -1)
            }
        }
        let out = proc.buffer.text
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        if code == 0, let error = AIHints.emptyAnswerError(agent: agentId, output: out) {
            return ThinkResult(output: out, error: error, hint: AIHints.hint(agent: agentId, text: error), ok: false, ms: ms)
        }
        if code == 0 { return ThinkResult(output: out, error: "", hint: "", ok: true, ms: ms) }
        let err = proc.timedOut ? "Timeout\n" + AIHints.exitError(code: code, output: out) : AIHints.exitError(code: code, output: out)
        return ThinkResult(output: out, error: err, hint: AIHints.hint(agent: agentId, text: out), ok: false, ms: ms)
    }
}
