import SwiftUI
import SwiftData
import FrogCore

/// Extra tools for project runs: git branch keep/discard, diff, acceptance check.
struct RunProjectTools: View {
    @Environment(ProjectBrain.self) private var brain
    @Environment(L10n.self) private var l
    @Bindable var run: AgentRunItem
    @Query private var prompts: [PromptItem]
    @State private var diff: String?
    @State private var message: String?
    @State private var verifying = false
    @State private var confirmDiscard = false

    var body: some View {
        let done = ["completed", "failed"].contains(run.status)
        let criteria = run.promptId.flatMap { id in prompts.first { $0.uid == id } }?.criteria ?? []
        if done && (!run.branch.isEmpty || !criteria.isEmpty || run.allowWrite) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if !run.branch.isEmpty { Chip(text: l.t("run.branch", ["b": run.branch]), color: Theme.aiPurple) }
                    if run.allowWrite {
                        Button(l.t("run.showDiff")) {
                            let dir = run.workdir
                            Task { diff = await Task.detached { Git.isRepo(dir) ? Git.diff(dir) : "" }.value }
                        }
                    }
                    if !run.branch.isEmpty && run.gitOutcome.isEmpty {
                        Button(l.t("run.keep")) {
                            let out = brain.keep(run, message: "AI: " + String(run.prompt.split(separator: "\n").first ?? "changes").prefix(60))
                            message = run.gitOutcome == "kept" ? l.t("run.kept", ["b": run.branch]) : out
                        }
                        Button(l.t("run.discard"), role: .destructive) { confirmDiscard = true }
                    }
                    if !run.gitOutcome.isEmpty { Chip(text: run.gitOutcome, color: run.gitOutcome == "kept" ? Theme.frog : .secondary) }
                    Spacer()
                    if !criteria.isEmpty {
                        if verifying { ProgressView().controlSize(.small); Text(l.t("run.verifying")).font(.caption) }
                        AiButtons(label: { l.t("run.verify", ["ai": $0]) }, action: { a in
                            verifying = true
                            Task { _ = await brain.verify(run, criteria: criteria, agent: a); verifying = false }
                        }, disabled: verifying, prominent: false).controlSize(.small)
                    }
                }
                if let message { Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                if !run.verifyResult.isEmpty {
                    MarkdownView(text: run.verifyResult).padding(8)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }
                if let diff {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(diff.components(separatedBy: "\n").prefix(3000).enumerated()), id: \.offset) { _, line in
                                Text(line.isEmpty ? " " : line).font(.caption.monospaced())
                                    .foregroundStyle(line.hasPrefix("+") ? Color.green : (line.hasPrefix("-") ? Color.red : (line.hasPrefix("@@") ? Color.blue : Color.primary)))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if diff.isEmpty { Text(l.t("pc.gitClean")).font(.caption) }
                        }
                        .textSelection(.enabled)
                    }
                    .frame(maxHeight: 220)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .confirmationDialog(l.t("run.discardConfirm", ["b": run.branch]), isPresented: $confirmDiscard) {
                Button(l.t("run.discard"), role: .destructive) {
                    let out = brain.discard(run)
                    message = run.gitOutcome == "discarded" ? l.t("run.discarded", ["b": run.baseBranch]) : out
                    diff = nil
                }
            }
        }
    }
}
