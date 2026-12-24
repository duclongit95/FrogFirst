import Foundation

// Pure helpers for running AI CLIs: prompts, CLI arguments, allowed-folder checks, error hints.

public enum AgentId: String, CaseIterable, Codable, Sendable {
    case claude, agy, devin, antigravity
    public var isCLI: Bool { self != .antigravity }
    /// CLIs that read their prompt from a task file in the working folder (the others read stdin).
    public var usesTaskFile: Bool { self == .agy || self == .devin }
    public var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .agy: return "Antigravity CLI"
        case .devin: return "Devin CLI"
        case .antigravity: return "Antigravity IDE"
        }
    }
}

public struct DelegateInput: Sendable {
    public var title: String
    public var description = ""
    public var consequence = ""
    public var keyArea = ""
    public var abcde: Abcde?
    public var dueDate: Date?
    public var goalTitle: String?
    public var goalDescription = ""
    public var steps: [String] = []
    public var note = ""
    public var language = "vi"
    public var allowWrite = false
    public var workdir = ""
    /// Project the task belongs to: name, notes & conventions (already redacted), risk level.
    public var projectName = ""
    public var projectNotes = ""
    public var projectRisk = ""
    public init(title: String) { self.title = title }
}

public enum AIPrompt {
    static let langName = ["vi": "Vietnamese (tiếng Việt)", "en": "English"]
    public static func languageName(_ code: String) -> String { langName[code] ?? langName["vi"]! }

    /// Prompt for delegating a task to an AI agent (title, goal, KRA, due, description, steps, consequence + rules).
    public static func delegate(_ p: DelegateInput) -> String {
        var l: [String] = ["# Task: \(p.title)", ""]
        if let g = p.goalTitle { l.append("- Goal: \(g)" + (p.goalDescription.isEmpty ? "" : " — \(p.goalDescription)")) }
        if !p.keyArea.isEmpty { l.append("- Key result area: \(p.keyArea)") }
        if let d = p.dueDate { l.append("- Due: \(Day.ymd(d))") }
        if let a = p.abcde { l.append("- Priority (ABCDE): \(a.rawValue)") }
        if !p.consequence.isEmpty { l.append("- Consequence if not done: \(p.consequence)") }
        let desc = p.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !desc.isEmpty { l += ["", "## Description", desc] }
        if !p.steps.isEmpty {
            l += ["", "## Steps"]
            for (i, s) in p.steps.enumerated() { l.append("\(i + 1). \(s)") }
        }
        let note = p.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { l += ["", "## Additional instructions", note] }
        let notes = p.projectNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !p.projectName.isEmpty || !notes.isEmpty {
            l += ["", "## Project" + (p.projectName.isEmpty ? "" : ": \(p.projectName)")]
            if !notes.isEmpty { l += ["Notes & conventions of this project (follow them; they override your defaults):", "", notes] }
        }
        l += ["", "## Rules"]
        l.append("- Work only inside the working folder" + (p.workdir.isEmpty ? "" : " (\(p.workdir))") + ". Do not read or change anything outside it.")
        l.append("- Never run destructive commands (rm -rf, git reset --hard, force push, dropping databases, deleting user data).")
        l.append(p.allowWrite
                 ? "- You may create and edit files in the working folder. Keep changes minimal and focused on this task."
                 : "- Read-only: do NOT modify any files. Analyse and propose changes instead.")
        if !p.projectRisk.isEmpty { l += ProjectAI.riskRules(p.projectRisk).map { "- " + $0 } }
        l.append("- Finish with a short summary: what you did, what is left, and anything the user must check.")
        if !p.steps.isEmpty {
            l.append("- The very last line of your answer must be `\(stepsMarker) ` followed by the numbers of the steps above that you fully completed, comma-separated (e.g. `\(stepsMarker) 1,2,4`), or `\(stepsMarker) none`.")
        }
        l.append("- Reply in \(languageName(p.language)).")
        return l.joined(separator: "\n")
    }

    public static let stepsMarker = "FROGFIRST_STEPS_DONE:"

    /// 0-based indexes of the steps the agent reported as done (last marker line wins), limited to `count`.
    public static func stepsDone(in output: String, count: Int) -> [Int]? {
        guard let line = output.components(separatedBy: .newlines).last(where: { $0.contains(stepsMarker) }) else { return nil }
        let tail = line.components(separatedBy: stepsMarker).last ?? ""
        let nums = tail.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        return Array(Set(nums.filter { $0 >= 1 && $0 <= count }.map { $0 - 1 })).sorted()
    }
}

public enum CLIArgs {
    /// Arguments for a CLI run. The prompt is never on the command line: claude reads stdin,
    /// agy is told to read `taskFile` (relative to the working folder), devin loads it with --prompt-file.
    public static func build(agent: AgentId, allowWrite: Bool, model: String?, plan: Bool, taskFile: String?,
                             help: String = "", extra: [String] = []) -> [String] {
        func supports(_ flag: String) -> Bool { help.isEmpty || help.contains(flag) }
        var a: [String] = []
        switch agent {
        case .claude:
            a += ["-p", "--output-format", "text"]
            if let model, !model.isEmpty { a += ["--model", model] }
            if allowWrite { a += ["--permission-mode", "acceptEdits"] }
            else if supports("--disallowedTools") { a += ["--disallowedTools", "Edit", "Write", "NotebookEdit", "Bash"] }
            if plan && supports("--no-session-persistence") { a.append("--no-session-persistence") }
        case .agy:
            if supports("--output-format") { a += ["--output-format", "text"] }
            if let model, !model.isEmpty { a += ["--model", model] }
            if allowWrite { a += ["--dangerously-skip-permissions"] + (supports("--sandbox") ? ["--sandbox"] : []) }
            a += extra
            a += ["-p", "Read the task file \(taskFile ?? ".frogfirst/task.md") in the current folder and carry it out. End with a short summary."]
        case .devin:
            // Print mode refuses every tool call that would need approval, so "auto" is read-only.
            // It cannot show the workspace-trust prompt either: FrogFirst's allowed folders take that role.
            a += ["-p", "--prompt-file", taskFile ?? ".frogfirst/task.md"]
            if supports("--respect-workspace-trust") { a += ["--respect-workspace-trust", "false"] }
            a += ["--permission-mode", allowWrite ? "accept-edits" : "auto"]
            if let model, !model.isEmpty { a += ["--model", model] }
            a += extra
        case .antigravity:
            break
        }
        return a
    }
}

/// Model ids of the Devin CLI. Every reasoning effort / speed tier is its own id (e.g. `swe-2-1-max`, `swe-2-1-max-priority`).
public enum DevinModels {
    /// SWE-2.1 at the highest reasoning effort; free on paid Devin plans (the -priority and -lightning ids are billed).
    public static let defaultModel = "swe-2-1-max"
    public static let listArgs = ["models", "list", "--format", "json"]

    /// Model ids found in the output of `devin models list` (JSON of any shape, or plain text).
    public static func parse(_ output: String) -> [String] {
        let re = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9._/-])[a-z][a-z0-9.]*(?:-[a-z0-9.]+)+(?![A-Za-z0-9._/-])"#)
        let ns = output as NSString
        var seen: Set<String> = []
        return re.matches(in: output, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range) }.filter { seen.insert($0).inserted }
    }

    /// The id to pass to --model: blank means the default; an id whose parts are listed in another order
    /// (`swe-2-1-priority-max`) is mapped to the listed one. Never falls back to a weaker model.
    public static func resolve(_ configured: String, available: [String]) -> String {
        let trimmed = configured.trimmingCharacters(in: .whitespacesAndNewlines)
        let want = trimmed.isEmpty ? defaultModel : trimmed
        if available.contains(want) { return want }
        let parts = want.split(separator: "-").sorted()
        return available.first { $0.split(separator: "-").sorted() == parts } ?? want
    }

    /// nil while the account's list is unknown.
    public static func isListed(_ model: String, available: [String]) -> Bool? {
        available.isEmpty ? nil : available.contains(model)
    }

    /// Listed ids of the same family (`swe-2-1…`), shown when the configured one is not available.
    public static func similar(to model: String, available: [String]) -> [String] {
        let family = model.split(separator: "-").prefix(3).joined(separator: "-")
        return available.filter { $0 == family || $0.hasPrefix(family + "-") }
    }
}

public enum WorkdirCheck: Equatable, Sendable {
    case ok(String)
    case outside(workdir: String, allowable: [String])
    case denied(workdir: String, reason: String)
    case missing(String)
    case required
}

public enum PathRules {
    /// Expands ~ and $VAR / ${VAR}, then standardizes (no symlink resolution: keep it pure).
    public static func expand(_ raw: String, home: String, env: [String: String] = [:]) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s == "~" { s = home } else if s.hasPrefix("~/") { s = home + String(s.dropFirst(1)) }
        if s.contains("$") {
            let re = try! NSRegularExpression(pattern: #"\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?"#)
            let ns = s as NSString
            var out = ""; var last = 0
            for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                let name = ns.substring(with: m.range(at: 1))
                out += name == "HOME" ? (env["HOME"] ?? home) : (env[name] ?? "")
                last = m.range.location + m.range.length
            }
            out += ns.substring(from: last)
            s = out
        }
        guard s.hasPrefix("/") else { return s }
        var std = (s as NSString).standardizingPath
        while std.count > 1 && std.hasSuffix("/") { std.removeLast() }
        return std
    }

    public static func isInside(_ path: String, _ root: String) -> Bool {
        path == root || path.hasPrefix(root == "/" ? "/" : root + "/")
    }

    public static func deniedReason(_ p: String, home: String) -> String? {
        if p == "/" || p == home { return "\(p) is too broad" }
        let trees = ["/System", "/Library", "/Applications", "/usr", "/private", "/bin", "/sbin", "/etc", "/var",
                     home + "/Library", home + "/.ssh", home + "/.aws", home + "/.kube", home + "/.gnupg", home + "/.azure"]
        if let hit = trees.first(where: { isInside(p, $0) }) { return "\(hit) is protected" }
        return nil
    }

    /// Validates a working folder against the allowed roots and the deny list.
    public static func check(_ raw: String, roots: [String], home: String, exists: (String) -> Bool) -> WorkdirCheck {
        guard !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return .required }
        let p = expand(raw, home: home)
        if let why = deniedReason(p, home: home) { return .denied(workdir: p, reason: why) }
        guard exists(p) else { return .missing(p) }
        let allowed = roots.map { expand($0, home: home) }.filter { deniedReason($0, home: home) == nil }
        guard allowed.contains(where: { isInside(p, $0) }) else { return .outside(workdir: p, allowable: allowed) }
        return .ok(p)
    }
}

/// macOS sandbox (sandbox-exec) for CLI agents that cannot be limited by their own permission flags (Antigravity CLI):
/// the process and its children may read anything but WRITE only inside the working folder, the system temp folders
/// and the agent's own state/cache folders. A write anywhere else fails with "Operation not permitted".
public enum Sandbox {
    public static let exec = "/usr/bin/sandbox-exec"
    /// System folders every process needs to write (temp files, /dev/null, ttys).
    public static let systemDirs = ["/private/tmp", "/private/var/folders", "/dev"]
    /// Home-relative folders where Antigravity / Gemini tooling keeps sign-in, settings and caches.
    public static let agyStateDirs = [".gemini", ".antigravity", ".agy", ".config/antigravity", ".config/gcloud", ".cache",
                                      "Library/Caches", "Library/Logs", "Library/Application Support/Antigravity",
                                      "Library/Application Support/antigravity", "Library/Application Support/Google",
                                      "Library/HTTPStorages"]

    /// Writable folders, workdir first. Paths are passed as -D parameters, never spliced into the profile text.
    public static func writable(workdir: String, home: String) -> [String] {
        let h = home.hasSuffix("/") ? String(home.dropLast()) : home
        return [workdir] + systemDirs + agyStateDirs.map { h + "/" + $0 }
    }

    /// SBPL profile: allow everything except file writes, then re-allow writes under parameters W0…Wn.
    public static func profile(count: Int) -> String {
        (["(version 1)", "(allow default)", "(deny file-write*)"]
            + (0..<count).map { "(allow file-write* (subpath (param \"W\($0)\")))" }).joined(separator: "\n")
    }

    /// Command + arguments that run `cmd args…` inside the sandbox.
    public static func wrap(cmd: String, args: [String], workdir: String, home: String) -> (cmd: String, args: [String]) {
        let dirs = writable(workdir: workdir, home: home)
        var a: [String] = []
        for (i, d) in dirs.enumerated() { a += ["-D", "W\(i)=\(d)"] }
        a += ["-p", profile(count: dirs.count), cmd]
        return (exec, a + args)
    }
}

public enum AIHints {
    /// Recognises common CLI failures and suggests a fix.
    public static func hint(agent: AgentId, text: String) -> String {
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        if agent == .claude && has("not logged in|please run /login|invalid api key|oauth token|authentication_error|\\b401\\b") {
            return "💡 Claude CLI chưa đăng nhập: mở Terminal, chạy `claude` rồi `/login` (hoặc `claude setup-token`)."
        }
        if agent == .agy && has("not logged in|unauthori[sz]ed|\\b401\\b|sign in|authenticat|login") {
            return "💡 Antigravity CLI chưa đăng nhập: chạy `agy` một lần trong Terminal và đăng nhập (hoặc mở Antigravity)."
        }
        if agent == .agy && has("quota|rate limit|\\b429\\b") { return "💡 Antigravity hết hạn mức: kiểm tra bằng `agy usage`." }
        if agent == .devin && has("untrusted workspace|workspace trust|not trusted") {
            return "💡 Devin CLI chưa tin cậy thư mục này: mở Terminal tại thư mục đó, chạy `devin` một lần và chọn Trust (hoặc `devin update`)."
        }
        if agent == .devin && has("(unknown|invalid|unsupported|unrecognized) model|model .*(not found|not available|unavailable|not supported)") {
            return "💡 Tài khoản Devin không có model này: chạy `devin models list` rồi sửa mã trong Cài đặt → Model của Devin."
        }
        if agent == .devin && has("quota|rate[_ ]limit|usage limit|too many requests|\\b429\\b") {
            return "💡 Devin hết hạn mức: bản Priority và Lightning bị tính phí, `swe-2-1-max` thì miễn phí. Đổi model trong Cài đặt hoặc đợi hạn mức mới."
        }
        if agent == .devin && has("not logged in|unauthenticated|unauthori[sz]ed|\\b401\\b|devin auth login|authentication failed") {
            return "💡 Devin CLI chưa đăng nhập: mở Terminal, chạy `devin auth login`."
        }
        if agent == .devin && has(noOutput) {
            return "💡 Devin dừng khi một thao tác cần bạn duyệt (vd: chạy lệnh shell). Bật quyền sửa file nếu việc cần sửa file, hoặc tự chạy lệnh đó trong Terminal."
        }
        if has("No such file or directory|command not found|ENOENT") {
            return "💡 Không tìm thấy CLI. Vào AI Hub bấm ↻ Quét lại AI."
        }
        if agent == .agy && has("operation not permitted|EPERM|read-only file system|sandbox") {
            return "💡 FrogFirst chạy Antigravity CLI trong sandbox: chỉ được ghi trong thư mục dự án. Nếu nó cần ghi ra ngoài (ví dụ cài gói toàn cục), hãy tự làm bước đó trong Terminal."
        }
        if has("operation not permitted|EPERM") {
            return "💡 macOS chặn truy cập file: cấp quyền Desktop/Documents hoặc Full Disk Access cho FrogFirst trong System Settings → Privacy & Security."
        }
        return ""
    }

    static let noOutput = "ended without an answer"

    /// Devin exits with code 0 and prints nothing when a tool call is refused: report that as a failure.
    public static func emptyAnswerError(agent: AgentId, output: String) -> String? {
        guard agent == .devin, output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return "\(agent.displayName) \(noOutput) (exit code 0, no output)"
    }

    /// "exit code N: <last 4 lines>"
    public static func exitError(code: Int32, output: String) -> String {
        let tail = output.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n").suffix(4).joined(separator: "\n")
        return "exit code \(code): " + (tail.isEmpty ? "(no output)" : tail)
    }
}
