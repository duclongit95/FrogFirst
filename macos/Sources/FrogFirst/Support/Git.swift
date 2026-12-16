import Foundation

/// Small git helper (runs /usr/bin/git with an argument array, never a shell).
enum Git {
    struct Result { var code: Int32; var out: String }

    static func run(_ dir: String, _ args: [String], timeout: TimeInterval = 20) -> Result {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", dir] + args
        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"; env["GIT_PAGER"] = "cat"; env["NO_COLOR"] = "1"
        p.environment = env
        let out = Pipe(); p.standardOutput = out; p.standardError = out
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return Result(code: -1, out: "git not available") }
        var data = Data()
        let deadline = Date().addingTimeInterval(timeout)
        let h = out.fileHandleForReading
        while p.isRunning && Date() < deadline {
            let chunk = h.availableData
            if chunk.isEmpty { usleep(20_000) } else { data.append(chunk) }
        }
        if p.isRunning { p.terminate() }
        data.append(h.readDataToEndOfFile())
        return Result(code: p.isRunning ? -1 : p.terminationStatus, out: String(decoding: data, as: UTF8.self))
    }

    static func isRepo(_ dir: String) -> Bool { run(dir, ["rev-parse", "--is-inside-work-tree"]).out.hasPrefix("true") }
    static func branch(_ dir: String) -> String { run(dir, ["branch", "--show-current"]).out.trimmingCharacters(in: .whitespacesAndNewlines) }
    static func status(_ dir: String) -> String { run(dir, ["status", "--short"]).out.trimmingCharacters(in: .newlines) }
    static func isClean(_ dir: String) -> Bool { status(dir).isEmpty }
    static func log(_ dir: String, _ n: Int = 15) -> String { run(dir, ["log", "--oneline", "-\(n)"]).out.trimmingCharacters(in: .newlines) }
    static func diffStat(_ dir: String) -> String {
        let tracked = run(dir, ["diff", "HEAD", "--stat"]).out
        let untracked = run(dir, ["ls-files", "--others", "--exclude-standard"]).out
            .split(separator: "\n").map { " \($0) (new)" }.joined(separator: "\n")
        return [tracked.trimmingCharacters(in: .newlines), untracked].filter { !$0.isEmpty }.joined(separator: "\n")
    }
    static func diff(_ dir: String, max: Int = 60_000) -> String {
        _ = run(dir, ["add", "-N", "."]) // show new files in the diff (intent-to-add only)
        let d = run(dir, ["diff", "HEAD"]).out
        return d.count > max ? String(d.prefix(max)) + "\n… [diff truncated]" : d
    }

    /// Creates and switches to a new branch (only on a clean tree). Returns the previous branch.
    static func startBranch(_ dir: String, name: String) -> String? {
        guard isRepo(dir), isClean(dir) else { return nil }
        let prev = branch(dir)
        guard !prev.isEmpty, run(dir, ["switch", "-c", name]).code == 0 else { return nil }
        return prev
    }

    static func commitAll(_ dir: String, message: String) -> Result {
        _ = run(dir, ["add", "-A"])
        return run(dir, ["commit", "-m", message])
    }

    /// Throws away every change on an AI branch and returns to `previous`, deleting the AI branch.
    static func discard(_ dir: String, aiBranch: String, previous: String) -> Result {
        guard branch(dir) == aiBranch, aiBranch.hasPrefix("ai/") else { return Result(code: 1, out: "Not on the AI branch \(aiBranch)") }
        _ = run(dir, ["reset", "--hard"])
        _ = run(dir, ["clean", "-fd"])
        let sw = run(dir, ["switch", previous])
        guard sw.code == 0 else { return sw }
        return run(dir, ["branch", "-D", aiBranch])
    }

    static func slug(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).replacingOccurrences(of: "đ", with: "d")
        let parts = folded.lowercased().split { !($0.isLetter || $0.isNumber) || !$0.isASCII }
        return parts.prefix(5).joined(separator: "-")
    }
}
