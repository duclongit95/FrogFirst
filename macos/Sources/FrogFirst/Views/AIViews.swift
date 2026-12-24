import SwiftUI
import SwiftData
import FrogCore

/// "Giao cho AI" sheet.
struct DelegateSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(AIRunner.self) private var ai
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Environment(\.dismiss) private var dismiss
    let task: TaskItem
    @State private var agentId: AgentId = .claude
    @State private var workdir = ""
    @State private var allowWrite = false
    @State private var note = ""
    @State private var outside: (workdir: String, allowable: [String])?
    @State private var error: String?

    var body: some View {
        let available = ai.agents.filter(\.available)
        VStack(alignment: .leading, spacing: 14) {
            Text(l.t("ai.delegateTitle")).font(.title2.bold())
            Text(task.title).font(.headline).foregroundStyle(.secondary)
            if available.isEmpty {
                Text(l.t("ai.noAgents")).foregroundStyle(.orange)
            } else {
                Picker(l.t("ai.chooseAgent"), selection: $agentId) {
                    ForEach(available) { a in
                        Text("\(a.id.icon) \(a.id.displayName)" + (a.id.isCLI ? "" : " · " + l.t("ai.handoff"))).tag(a.id)
                    }
                }
                Text(l.t(ai.agent(agentId).noteKey)).font(.caption).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 6) {
                    Text(l.t("ai.workdir")).font(.caption).foregroundStyle(.secondary)
                    HStack {
                        TextField("~/Desktop/Projects/…", text: $workdir).textFieldStyle(.roundedBorder)
                        Menu(l.t("ai.recent")) {
                            ForEach(store.settings.recentWorkdirs, id: \.self) { w in Button(w) { workdir = w } }
                            if store.settings.recentWorkdirs.isEmpty { Text("—") }
                        }
                        .frame(width: 110)
                        Button(l.t("ai.pick")) { if let p = ai.pickFolder(start: workdir.isEmpty ? store.settings.defaultWorkdir : workdir) { workdir = p } }
                    }
                    HStack(spacing: 6) {
                        ForEach(store.settings.recentWorkdirs.prefix(4), id: \.self) { w in
                            Button((w as NSString).lastPathComponent) { workdir = w }.buttonStyle(.link).font(.caption)
                        }
                    }
                }
                if agentId.isCLI {
                    Toggle(l.t("ai.allowWrite"), isOn: $allowWrite)
                    if allowWrite {
                        Text(l.t("ai.writeWarn")).font(.caption).foregroundStyle(.orange)
                        Text(l.t("ai.branchNote")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(l.t("ai.extra")).font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $note).frame(height: 70).font(.body)
                        .scrollContentBackground(.hidden).padding(4)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                }
                if let outside {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(l.t("ai.outside", ["workdir": ai.abbreviate(outside.workdir)])).bold()
                        Text(l.t("ai.roots") + ": " + outside.allowable.map(ai.abbreviate).joined(separator: ", ")).font(.caption)
                        Button(l.t("ai.allowAndSend")) { _ = ai.addRoot(outside.workdir); send() }.buttonStyle(.borderedProminent).tint(.orange)
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.yellow.opacity(0.7)))
                }
                if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            }
            HStack {
                Spacer()
                Button(l.t("common.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l.t("ai.send"), action: send).keyboardShortcut(.defaultAction).disabled(available.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 560)
        .onAppear {
            if ai.agent(ai.preferredAutoAgent).available { agentId = ai.preferredAutoAgent }
            else if !ai.agent(agentId).available, let first = available.first { agentId = first.id }
            let projectFolder = store.project(task.projectId)?.folder ?? ""
            workdir = !task.workdir.isEmpty ? task.workdir
                : (!projectFolder.isEmpty ? projectFolder : (store.settings.recentWorkdirs.first ?? store.settings.defaultWorkdir))
        }
        .onChange(of: workdir) { outside = nil; error = nil }
    }

    private func send() {
        outside = nil; error = nil
        do {
            let run = try ai.delegate(task: task, agentId: agentId, workdir: workdir, allowWrite: agentId.isCLI && allowWrite, note: note)
            ui.viewRun = run.uid // replaces this sheet with the run viewer
        } catch let e as DelegateError {
            if case .outsideRoots(let w, let allow) = e { outside = (w, allow) } else { error = e.message }
        } catch { self.error = error.localizedDescription }
    }
}

/// Live view of one AI run: status, log (auto-scroll), error + hint, cancel, paste box for semi-automatic runs.
struct RunViewer: View {
    @Environment(AIRunner.self) private var ai
    @Environment(L10n.self) private var l
    @Environment(\.dismiss) private var dismiss
    @Query private var runs: [AgentRunItem]
    @Query private var tasks: [TaskItem]
    let runId: String
    @State private var pasted = ""
    @State private var showPrompt = false
    @State private var rawText = false

    var body: some View {
        if let run = runs.first(where: { $0.uid == runId }) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(l.t("ai.runTitle")).font(.title2.bold())
                    RunStatusChip(status: run.status)
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        if let s = run.startedAt {
                            Text(l.t("ai.elapsed", ["s": Fmt.clock(Int((run.endedAt ?? ctx.date).timeIntervalSince(s)))])).monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                HStack(spacing: 10) {
                    Text(run.agentName).bold()
                    if let t = tasks.first(where: { $0.uid == run.taskId }) { Text("· " + t.title).lineLimit(1) }
                    Spacer()
                    Text(ai.abbreviate(run.workdir)).font(.caption.monospaced()).foregroundStyle(.secondary)
                    Chip(text: run.allowWrite ? l.t("ai.write") : l.t("ai.readOnly"), color: run.allowWrite ? .orange : .secondary)
                }
                if !run.error.isEmpty {
                    Text(run.error).font(.callout.monospaced()).foregroundStyle(.red).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10).background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                if !run.hint.isEmpty { Text(run.hint).font(.callout).textSelection(.enabled) }
                if !run.stepIds.isEmpty && run.status == "completed" {
                    HStack {
                        Chip(text: l.t("run.stepsDone", ["n": run.stepsDoneIds.count, "t": run.stepIds.count]),
                             color: run.stepsDoneIds.count == run.stepIds.count ? Theme.frog : .orange)
                        Text(l.t("run.stepsDoneHint")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if run.gitNote == "dirty" { Text(l.t("run.gitDirty")).font(.caption).foregroundStyle(.orange) }
                RunProjectTools(run: run)
                HStack {
                    Text(l.t("ai.output")).font(.headline)
                    Spacer()
                    Picker("", selection: $rawText) {
                        Text("Markdown").tag(false)
                        Text(l.t("ai.rawText")).tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        Group {
                            if run.output.isEmpty {
                                Text(l.t("ai.noOutput")).foregroundStyle(.secondary)
                            } else if rawText || run.status == "running" {
                                Text(run.output).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                            } else {
                                MarkdownView(text: run.output)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        Color.clear.frame(height: 1).id("end")
                    }
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                    .onChange(of: run.output) { if run.status == "running" { proxy.scrollTo("end", anchor: .bottom) } }
                }
                if run.status == "handoff" {
                    Text(l.t("ai.handoffHelp")).font(.callout)
                    TextEditor(text: $pasted).frame(height: 90).font(.body.monospaced())
                        .scrollContentBackground(.hidden).padding(4)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                }
                DisclosureGroup(l.t("ai.prompt"), isExpanded: $showPrompt) {
                    ScrollView { MarkdownView(text: run.prompt).font(.callout).padding(10) }
                        .frame(maxHeight: 180)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }
                HStack {
                    if ["queued", "running", "handoff"].contains(run.status) {
                        Button(l.t("ai.cancel"), role: .destructive) { ai.cancel(run.uid) }
                    }
                    Spacer()
                    if run.status == "handoff" {
                        Button(l.t("ai.submitResult")) { ai.submitResult(run.uid, text: pasted) }
                            .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Button(l.t("common.close")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
            .padding(20)
            .frame(minWidth: 760, idealWidth: 880, minHeight: 620, idealHeight: 760)
        } else {
            Text("—").padding(40).onAppear { dismiss() }
        }
    }
}

struct RunStatusChip: View {
    @Environment(L10n.self) private var l
    let status: String
    var body: some View {
        let color: Color = switch status {
        case "completed": Theme.frog
        case "failed": .red
        case "running", "queued": Theme.aiPurple
        case "handoff": .orange
        default: .secondary
        }
        HStack(spacing: 4) {
            if status == "running" { ProgressView().controlSize(.mini) }
            Chip(text: l.t("ai.st.\(status)"), color: color)
        }
    }
}

/// AI runs of one task (inside the task drawer).
struct AiHistory: View {
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query(sort: \AgentRunItem.createdAt, order: .reverse) private var runs: [AgentRunItem]
    let taskId: String
    var body: some View {
        let mine = runs.filter { $0.taskId == taskId }
        if !mine.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(l.t("task.aiHistory")).font(.caption).foregroundStyle(.secondary)
                ForEach(mine.prefix(8)) { r in
                    HStack {
                        RunStatusChip(status: r.status)
                        Text(r.agentName).font(.callout)
                        Spacer()
                        Text(Fmt.shortDate(r.createdAt)).font(.caption).foregroundStyle(.secondary)
                        Button(l.t("ai.open")) { ui.viewRun = r.uid }.controlSize(.small)
                    }
                }
            }
        }
    }
}

struct AiHubView: View {
    @Environment(AppStore.self) private var store
    @Environment(AIRunner.self) private var ai
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query(sort: \AgentRunItem.createdAt, order: .reverse) private var runs: [AgentRunItem]
    @Query private var tasks: [TaskItem]
    @State private var manual = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom) {
                    PageHeader(page: .ai)
                    Spacer()
                    if let t = ai.scannedAt { Text(l.t("ai.scanned", ["t": t.formatted(date: .omitted, time: .shortened)])).font(.caption).foregroundStyle(.secondary) }
                    Button(l.t("ai.rescan")) { Task { await ai.scan() } }.disabled(ai.scanning)
                }
                Text(l.t("ai.hubIntro")).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], spacing: 12) {
                    ForEach(ai.agents) { a in agentCard(a) }
                }
                Card {
                    SectionTitle(text: l.t("ai.roots"))
                    Text(l.t("ai.rootsHelp")).font(.caption).foregroundStyle(.secondary)
                    ForEach(store.settings.allowedRoots, id: \.self) { r in
                        HStack {
                            Image(systemName: "folder")
                            Text(r).font(.callout.monospaced())
                            if case .missing = ai.check(r) { Text(l.t("ai.missing")).foregroundStyle(.orange).font(.caption) }
                            Spacer()
                            Button(l.t("ai.remove")) { ai.removeRoot(r) }.controlSize(.small)
                        }
                    }
                    HStack {
                        Button(l.t("ai.pick")) { _ = ai.pickFolder(start: store.settings.defaultWorkdir) }
                        TextField("~/Desktop/Projects/…", text: $manual).textFieldStyle(.roundedBorder).frame(maxWidth: 320)
                        Button(l.t("ai.addManual")) { if ai.addRoot(manual) != nil { manual = "" } }.disabled(manual.isEmpty)
                    }
                }
                Card {
                    SectionTitle(text: l.t("ai.recentRuns"))
                    if runs.isEmpty { EmptyHint(text: l.t("ai.noRuns")) }
                    ForEach(runs.prefix(30)) { r in
                        HStack {
                            Text(r.createdAt.formatted(date: .numeric, time: .shortened)).font(.caption.monospacedDigit()).frame(width: 130, alignment: .leading)
                            Text(r.agentName).frame(width: 130, alignment: .leading)
                            Text(tasks.first { $0.uid == r.taskId }?.title ?? "—").lineLimit(1)
                            Spacer()
                            RunStatusChip(status: r.status)
                            Button(l.t("ai.open")) { ui.viewRun = r.uid }.controlSize(.small)
                        }
                        Divider()
                    }
                }
            }
            .padding(24)
        }
        .task { await ai.scan() }
    }

    private func agentCard(_ a: AgentInfo) -> some View {
        Card(accent: a.available ? a.id.tint.opacity(0.6) : nil) {
            HStack {
                Text("\(a.id.icon) \(a.id.displayName)").font(.headline)
                Spacer()
                if a.available { Chip(text: l.t("ai.ready"), color: Theme.frog) } else { Chip(text: l.t("ai.notInstalled"), color: .secondary) }
            }
            Text(l.t(a.noteKey)).font(.caption).foregroundStyle(.secondary)
            if let p = a.path { Text(ai.abbreviate(p)).font(.caption.monospaced()) }
            if let v = a.version { Text("\(l.t("ai.version")): \(v)").font(.caption) }
            if a.id == .devin && a.installed { DevinModelStatus() }
            if !a.installed {
                Text(l.t("ai.install") + ":").font(.caption.bold())
                Text(a.install).font(.caption.monospaced()).textSelection(.enabled)
            }
        }
    }
}
