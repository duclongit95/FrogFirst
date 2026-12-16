import Foundation
import FrogCore

/// Reads a project folder into a compact, secret-free snapshot for AI prompts.
enum ProjectContext {
    struct Snapshot: Sendable {
        var digest: String
        var redactions: Int
        var attachments: [(name: String, text: String)]
        var gitBranch: String
        var isRepo: Bool
    }

    static func home() -> String { FileManager.default.homeDirectoryForCurrentUser.path }

    /// Relative paths under `root` (depth ≤ 4, noisy folders skipped, secrets excluded), capped.
    static func listFiles(_ root: String, max: Int = 1500) -> [String] {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: root)
        guard let en = fm.enumerator(at: base, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsPackageDescendants]) else { return [] }
        var out: [String] = []
        for case let url as URL in en {
            let rel = String(url.path.dropFirst(base.path.count + 1))
            let name = url.lastPathComponent
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                if ContextFiles.skipDirs.contains(name) || name.hasPrefix(".") || rel.split(separator: "/").count >= 4 { en.skipDescendants() }
                if ContextFiles.skipDirs.contains(name) || name.hasPrefix(".") { continue }
            } else if name == ".DS_Store" || Secrets.isSecretFile(rel) { continue }
            if name.hasPrefix(".") && !["CLAUDE.md"].contains(name) && !isDir { continue }
            out.append(rel)
            if out.count >= max { break }
        }
        return out
    }

    static func readText(_ path: String, max: Int) -> String? {
        guard let data = FileManager.default.contents(atPath: path), data.count < 2_000_000,
              let s = String(data: data.prefix(max * 4), encoding: .utf8) else { return nil }
        return ContextFiles.clip(s, max)
    }

    static func snapshot(folder: String, attachments: [String]) -> Snapshot {
        let root = PathRules.expand(folder, home: home())
        var redactions = 0
        var parts: [String] = []
        var isRepo = false, branch = ""
        if !folder.isEmpty, FileManager.default.fileExists(atPath: root) {
            let files = listFiles(root)
            parts += ["#### Tree", "```", ContextFiles.tree(files), "```"]
            var budget = 40_000
            for rel in ContextFiles.pick(files) {
                guard budget > 0, let t = readText(root + "/" + rel, max: min(8000, budget)) else { continue }
                let (clean, n) = Secrets.redact(t); redactions += n
                budget -= clean.count
                parts += ["", "#### File: \(rel)", "```", clean, "```"]
            }
            if Git.isRepo(root) {
                isRepo = true
                branch = Git.branch(root)
                parts += ["", "#### Git", "Branch: \(branch)", "Recent commits:", "```", Git.log(root), "```"]
                let st = Git.status(root)
                if !st.isEmpty { parts += ["Uncommitted changes:", "```", ContextFiles.clip(st, 3000), "```"] }
            }
        }
        var atts: [(String, String)] = []
        for a in attachments where !Secrets.isSecretFile(a) {
            guard let t = readText(a, max: 8000) else { continue }
            let (clean, n) = Secrets.redact(t); redactions += n
            atts.append(((a as NSString).lastPathComponent, clean))
        }
        return Snapshot(digest: parts.joined(separator: "\n"), redactions: redactions,
                        attachments: atts.map { (name: $0.0, text: $0.1) }, gitBranch: branch, isRepo: isRepo)
    }
}
