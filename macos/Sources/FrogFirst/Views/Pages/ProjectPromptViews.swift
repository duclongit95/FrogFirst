import SwiftUI
import SwiftData
import AppKit
import FrogCore

/// Shows "{ai} is {what}… mm:ss" with a cancel button while the project brain works.
struct BrainBusy: View {
    @Environment(ProjectBrain.self) private var brain
    @Environment(L10n.self) private var l
    let project: ProjectItem
    var body: some View {
        if let b = brain.busy[project.uid] {
            HStack {
                ProgressView().controlSize(.small)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(l.t("pc.working", ["ai": b.agent.displayName, "what": l.t("pc.what.\(b.what)"),
                                            "s": Fmt.clock(Int(ctx.date.timeIntervalSince(b.since)))]))
                }
                if let c = brain.chainStatus[project.uid] { Chip(text: c, color: Theme.aiPurple) }
                Spacer()
                Button(l.t("common.cancel")) { brain.cancel(project) }
            }
            .padding(10).background(Theme.aiPurple.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
        if let e = brain.errors[project.uid] {
            HStack(alignment: .top) {
                Text(e).font(.callout.monospaced()).foregroundStyle(.red).textSelection(.enabled)
                Spacer()
                Button { brain.clearError(project) } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
            }
            .padding(10).background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

// MARK: - Compose tab

struct ProjectComposeTab: View {
    @Environment(AppStore.self) private var store
    @Environment(ProjectBrain.self) private var brain
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let project: ProjectItem
    @Query(sort: \PromptItem.updatedAt, order: .reverse) private var prompts: [PromptItem]
    @State private var request = ""
    @State private var target: PromptTarget = .claudeCode
    @State private var clarifyFirst = false
    @State private var answers: [String] = []

    var body: some View {
        let templates = prompts.filter { $0.isTemplate && ($0.projectId == nil || $0.projectId == project.uid) }
        let current = brain.draft[project.uid].flatMap { id in prompts.first { $0.uid == id } }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if brain.usableFolder(project) == nil { Text("⚠ " + l.t("pc.folderMissing")).font(.callout).foregroundStyle(.orange) }
                HStack {
                    Text(l.t("pc.request")).font(.headline)
                    Spacer()
                    Menu(l.t("pc.useTemplate")) {
                        ForEach(templates) { t in Button(t.title) { request = fillTemplate(t.prompt) } }
                    }
                    .frame(width: 140)
                    Picker(l.t("pc.target"), selection: $target) {
                        ForEach(PromptTarget.allCases, id: \.self) { Text(l.t("pc.target.\($0.rawValue)")).tag($0) }
                    }
                    .frame(width: 330)
                }
                TextEditor(text: $request).font(.body).frame(minHeight: 110)
                    .scrollContentBackground(.hidden).padding(6)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .topLeading) {
                        if request.isEmpty { Text(l.t("pc.requestPh")).foregroundStyle(.tertiary).padding(10).allowsHitTesting(false) }
                    }
                HStack(alignment: .top) {
                    Toggle(l.t("pc.clarifyFirst"), isOn: $clarifyFirst).toggleStyle(.checkbox)
                    Spacer()
                    AiButtons(label: { l.t(clarifyFirst ? "pc.ask" : "pc.compose", ["ai": $0]) }, action: { id in
                        if clarifyFirst { brain.clarify(project, request: request, target: target, agent: id) }
                        else { brain.compose(project, request: request, target: target, agent: id) }
                    }, disabled: request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || brain.isBusy(project))
                }
                if let n = brain.redactions[project.uid], n > 0 { Text(l.t("pc.redacted", ["n": n])).font(.caption).foregroundStyle(.secondary) }
                BrainBusy(project: project)
                if let qs = brain.questions[project.uid], !qs.isEmpty {
                    Card(accent: Theme.aiPurple.opacity(0.5)) {
                        SectionTitle(text: l.t("pc.questions"))
                        ForEach(Array(qs.enumerated()), id: \.offset) { i, q in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(i + 1). \(q)").bold()
                                TextField(l.t("pc.answerPh"), text: Binding(get: { i < answers.count ? answers[i] : "" },
                                                                             set: { v in while answers.count <= i { answers.append("") }; answers[i] = v }),
                                          axis: .vertical).lineLimit(1...3).textFieldStyle(.roundedBorder)
                            }
                        }
                        AiButtons(label: { l.t("pc.composeNow", ["ai": $0]) }, action: { id in
                            let pairs = qs.enumerated().compactMap { i, q -> (q: String, a: String)? in
                                let a = i < answers.count ? answers[i].trimmingCharacters(in: .whitespaces) : ""
                                return a.isEmpty ? nil : (q: q, a: a)
                            }
                            brain.compose(project, request: request, target: target, agent: id, answers: pairs)
                        }, disabled: brain.isBusy(project))
                    }
                }
                if let current { PromptResultView(project: project, prompt: current) }
            }
        }
        .onAppear {
            if !ui.composeRequest.isEmpty { request = ui.composeRequest; ui.composeRequest = "" }
        }
    }

    private func fillTemplate(_ t: String) -> String {
        ProjectAI.fill(t, ["project": project.name, "folder": project.folder, "date": Day.ymd(),
                           "request": request.isEmpty ? "…" : request, "task": "…"])
    }
}

/// A composed / saved prompt with all actions.
struct PromptResultView: View {
    @Environment(AppStore.self) private var store
    @Environment(ProjectBrain.self) private var brain
    @Environment(AIRunner.self) private var ai
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let project: ProjectItem
    @Bindable var prompt: PromptItem
    @State private var editing = false
    @State private var allowWrite = false
    @State private var feedback = ""
    @State private var picked: Set<Int> = []
    @State private var message: String?
    @State private var writer: AgentId = .claude
    @State private var reviewer: AgentId = .agy
    @State private var outside: String?

    var body: some View {
        let tasks = brain.suggested[prompt.uid] ?? []
        Card(accent: Theme.aiPurple.opacity(0.6)) {
            HStack {
                TextField("", text: $prompt.title).font(.title3.bold()).textFieldStyle(.plain)
                Chip(text: l.t("pc.version", ["v": prompt.version]))
                Chip(text: l.t("pc.status.\(prompt.status)"), color: prompt.status == "draft" ? .orange : Theme.frog)
                Chip(text: l.t("pc.target.\(prompt.target)"))
                Spacer()
                Picker("", selection: $editing) { Text(l.t("proj.preview")).tag(false); Text(l.t("proj.editMode")).tag(true) }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 140)
            }
            if !prompt.request.isEmpty { Text("› " + prompt.request).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
            if editing {
                TextEditor(text: $prompt.prompt).font(.body.monospaced()).frame(minHeight: 260)
                    .scrollContentBackground(.hidden).padding(6)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            } else {
                ScrollView { MarkdownView(text: prompt.prompt).padding(12) }
                    .frame(minHeight: 180, maxHeight: 420)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }
            if !prompt.criteria.isEmpty { bullets(l.t("pc.criteria"), prompt.criteria.map { "☐ " + $0 }) }
            if !prompt.assumptions.isEmpty { bullets(l.t("pc.assumptions"), prompt.assumptions) }
            if !prompt.questions.isEmpty { bullets(l.t("pc.openQuestions"), prompt.questions) }
            if !tasks.isEmpty {
                Text(l.t("pc.tasks")).font(.subheadline.bold())
                ForEach(Array(tasks.enumerated()), id: \.offset) { i, t in
                    Toggle(isOn: Binding(get: { picked.contains(i) }, set: { if $0 { picked.insert(i) } else { picked.remove(i) } })) {
                        HStack(alignment: .top) {
                            AbcdeBadge(abcde: Abcde(rawValue: t.abcde))
                            VStack(alignment: .leading) {
                                Text(t.title)
                                if !t.steps.isEmpty { Text(t.steps.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                            }
                            Text(Fmt.minutes(t.estimateMin)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
                Button(l.t("pc.createTasks", ["n": picked.count])) {
                    let n = brain.createTasks(project, from: prompt, indexes: picked)
                    picked = []; message = l.t("pc.tasksCreated", ["n": n])
                }
                .disabled(picked.isEmpty)
            }
            Divider()
            HStack(spacing: 8) {
                Button(l.t("pc.copy")) { copy(); message = l.t("pc.copied") }
                if prompt.status == "draft" {
                    Button(l.t("pc.save")) { prompt.status = "saved"; prompt.updatedAt = Date(); store.save(); message = l.t("pc.saved") }
                }
                Button(l.t("pc.saveAsTemplate")) {
                    let t = PromptItem(projectId: project.uid, title: prompt.title)
                    t.prompt = prompt.prompt; t.isTemplate = true; t.status = "saved"; t.target = prompt.target
                    store.context.insert(t); store.save(); message = l.t("pc.saved")
                }
                Button(l.t("pc.terminal")) { openTerminal() }.help(l.t("pc.terminalHelp"))
                Spacer()
            }
            if let message { Text(message).font(.caption).foregroundStyle(Theme.frog) }
            VStack(alignment: .leading, spacing: 6) {
                Toggle(l.t("pc.allowWrite"), isOn: $allowWrite).toggleStyle(.checkbox)
                if allowWrite && project.risk == "production" { Text(l.t("pc.prodWarn")).font(.caption).foregroundStyle(.red) }
                AiButtons(label: { l.t("pc.run", ["ai": $0]) }, action: { run($0) }, disabled: brain.usableFolder(project) == nil)
                if let outside {
                    HStack {
                        Text(l.t("ai.outside", ["workdir": outside])).font(.callout)
                        Button(l.t("ai.allowAndSend")) { _ = ai.addRoot(outside); self.outside = nil }.buttonStyle(.borderedProminent).tint(.orange)
                    }
                    .padding(8).background(Color.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            DisclosureGroup(l.t("pc.chain")) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Picker(l.t("pc.chainWriter"), selection: $writer) {
                            ForEach(AgentId.cliAgents, id: \.self) { Text($0.displayName).tag($0) }
                        }.frame(width: 240)
                        Picker(l.t("pc.chainReviewer"), selection: $reviewer) {
                            ForEach(AgentId.cliAgents, id: \.self) { Text($0.displayName).tag($0) }
                        }.frame(width: 240)
                        Button(l.t("pc.chainRun")) { brain.runChain(project, prompt, writer: writer, reviewer: reviewer) }
                            .disabled(brain.isBusy(project) || brain.usableFolder(project) == nil || !ai.agent(writer).available || !ai.agent(reviewer).available)
                    }
                    Text(l.t("pc.chainHelp")).font(.caption).foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            }
            VStack(alignment: .leading, spacing: 6) {
                TextField(l.t("pc.feedbackPh"), text: $feedback, axis: .vertical).lineLimit(1...3).textFieldStyle(.roundedBorder)
                AiButtons(label: { l.t("pc.regenerate") + " · " + $0 }, action: { id in
                    brain.compose(project, request: prompt.request, target: PromptTarget(rawValue: prompt.target) ?? .claudeCode, agent: id,
                                  base: prompt, feedback: feedback)
                    feedback = ""
                }, disabled: brain.isBusy(project), prominent: false)
            }
        }
        .onChange(of: prompt.prompt) { prompt.updatedAt = Date(); store.save() }
        .onChange(of: prompt.title) { store.save() }
    }

    private func bullets(_ title: String, _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.bold())
            ForEach(items, id: \.self) { Text("• " + $0).font(.callout) }
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt.prompt, forType: .string)
        if prompt.status == "draft" { prompt.status = "saved" }
        prompt.lastUsedAt = Date(); store.save()
    }

    private func run(_ agent: AgentId) {
        outside = nil
        do {
            let r = try brain.run(project, prompt, agent: agent, allowWrite: allowWrite)
            ui.viewRun = r.uid
        } catch let e as DelegateError {
            if case .outsideRoots(let w, _) = e { outside = w } else { message = e.message }
        } catch { message = error.localizedDescription }
    }

    /// Opens Terminal in the project folder and starts `claude`; the prompt is on the clipboard.
    private func openTerminal() {
        copy()
        let dir = PathRules.expand(project.folder, home: ProjectContext.home())
        let escaped = dir.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let cmd = dir.isEmpty ? "\"claude\"" : "\"cd \" & quoted form of \"\(escaped)\" & \" && claude\""
        let script = """
        tell application "Terminal"
            activate
            do script \(cmd)
        end tell
        """
        var err: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&err)
        message = err == nil ? l.t("pc.terminalHelp") : (err?["NSAppleScriptErrorMessage"] as? String ?? "Terminal error")
    }
}

// MARK: - Library

struct ProjectLibraryTab: View {
    @Environment(AppStore.self) private var store
    @Environment(ProjectBrain.self) private var brain
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let project: ProjectItem
    @Query(sort: \PromptItem.updatedAt, order: .reverse) private var prompts: [PromptItem]
    @State private var search = ""
    @State private var selected: String?
    @State private var showTemplates = false

    var body: some View {
        let mine = prompts.filter { p in
            (showTemplates ? (p.isTemplate && (p.projectId == nil || p.projectId == project.uid))
                           : (!p.isTemplate && p.projectId == project.uid && p.status != "draft"))
            && (search.isEmpty || p.title.localizedCaseInsensitiveContains(search) || p.prompt.localizedCaseInsensitiveContains(search))
        }
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("", selection: $showTemplates) {
                    Text(l.t("proj.tab.library")).tag(false); Text(l.t("pc.templates")).tag(true)
                }
                .pickerStyle(.segmented).labelsHidden()
                TextField(l.t("common.search"), text: $search).textFieldStyle(.roundedBorder)
                if showTemplates {
                    Button(l.t("pc.newTemplate")) {
                        let t = PromptItem(projectId: project.uid, title: l.t("pc.newTemplate"))
                        t.isTemplate = true; t.status = "saved"; t.prompt = "{{request}}"
                        store.context.insert(t); store.save(); selected = t.uid
                    }
                    Text(l.t("pc.vars")).font(.caption2).foregroundStyle(.secondary)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(mine) { p in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.title).font(.callout.bold()).lineLimit(2)
                                HStack(spacing: 6) {
                                    if !p.isTemplate { Text(l.t("pc.version", ["v": p.version])).font(.caption2) }
                                    Text(p.updatedAt.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(.secondary)
                                    if p.isTemplate && p.projectId == nil { Text("★").font(.caption2).foregroundStyle(Theme.orange) }
                                }
                            }
                            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(selected == p.uid ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                            .onTapGesture { selected = p.uid }
                        }
                        if mine.isEmpty { EmptyHint(text: l.t("pc.libraryEmpty")) }
                    }
                }
            }
            .frame(width: 280)
            ScrollView {
                if let id = selected, let p = prompts.first(where: { $0.uid == id }) {
                    if p.isTemplate { TemplateEditor(template: p, project: project) { selected = nil } }
                    else {
                        VStack(alignment: .leading, spacing: 8) {
                            versionChain(p)
                            PromptResultView(project: project, prompt: p)
                            HStack {
                                Spacer()
                                Button(l.t("common.delete"), role: .destructive) { store.context.delete(p); store.save(); selected = nil }
                            }
                        }
                    }
                } else { EmptyHint(text: "←") }
            }
        }
    }

    @ViewBuilder private func versionChain(_ p: PromptItem) -> some View {
        let related = prompts.filter { $0.projectId == p.projectId && !$0.isTemplate && ($0.uid == p.uid || $0.parentId == p.uid || p.parentId == $0.uid) }
            .sorted { $0.version < $1.version }
        if related.count > 1 {
            HStack {
                ForEach(related) { r in
                    Button(l.t("pc.version", ["v": r.version])) { selected = r.uid }
                        .buttonStyle(.bordered).tint(r.uid == p.uid ? Theme.aiPurple : .secondary)
                }
            }
        }
    }
}

struct TemplateEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Bindable var template: PromptItem
    let project: ProjectItem
    let onDelete: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("", text: $template.title).font(.title3.bold()).textFieldStyle(.roundedBorder)
            TextEditor(text: $template.prompt).font(.body.monospaced()).frame(minHeight: 220)
                .scrollContentBackground(.hidden).padding(6)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            Text(l.t("pc.vars") + " · " + ProjectAI.variables(in: template.prompt).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(l.t("pc.useTemplate")) {
                    ui.composeRequest = ProjectAI.fill(template.prompt, ["project": project.name, "folder": project.folder, "date": Day.ymd()])
                    ui.projectTab = "compose"
                }
                .buttonStyle(.borderedProminent)
                Spacer()
                Button(l.t("common.delete"), role: .destructive) { store.context.delete(template); store.save(); onDelete() }
            }
        }
        .onChange(of: template.prompt) { template.updatedAt = Date(); store.save() }
        .onChange(of: template.title) { store.save() }
    }
}

// MARK: - Overview AI tools (context summary, CLAUDE.md, review, git)

struct ProjectAIToolsCard: View {
    @Environment(AppStore.self) private var store
    @Environment(ProjectBrain.self) private var brain
    @Environment(L10n.self) private var l
    @Bindable var project: ProjectItem
    @State private var git: (repo: Bool, branch: String, status: String, log: String)?
    @State private var alsoAgents = true

    var body: some View {
        Card(accent: Theme.aiPurple.opacity(0.5)) {
            SectionTitle(text: l.t("pc.contextTitle"))
            BrainBusy(project: project)
            if project.contextSummary.isEmpty { Text(l.t("pc.contextEmpty")).font(.callout).foregroundStyle(.secondary) }
            else {
                if let t = project.contextAt { Text(l.t("pc.contextAt", ["t": t.formatted(date: .abbreviated, time: .shortened)])).font(.caption).foregroundStyle(.secondary) }
                ScrollView { MarkdownView(text: project.contextSummary) }.frame(maxHeight: 220)
            }
            AiButtons(label: { l.t("pc.contextRefresh", ["ai": $0]) }, action: { brain.refreshContext(project, agent: $0) },
                      disabled: brain.isBusy(project), prominent: false).controlSize(.small)
            AiButtons(label: { l.t("pc.claudeMd", ["ai": $0]) }, action: { brain.proposeClaudeMd(project, agent: $0) },
                      disabled: brain.isBusy(project) || brain.usableFolder(project) == nil, prominent: false).controlSize(.small)
            AiButtons(label: { l.t("pc.review", ["ai": $0]) }, action: { brain.review(project, agent: $0) },
                      disabled: brain.isBusy(project), prominent: false).controlSize(.small)
            if let c = brain.claudeMd[project.uid] {
                Divider()
                Text(l.t("pc.claudeMdTitle")).font(.subheadline.bold())
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(ProjectAI.lineDiff(c.old, c.new).enumerated()), id: \.offset) { _, line in
                            Text(line).font(.caption.monospaced())
                                .foregroundStyle(line.hasPrefix("+ ") ? Color.green : (line.hasPrefix("- ") ? Color.red : Color.secondary))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 260)
                HStack {
                    Toggle(l.t("pc.claudeMdAgents"), isOn: $alsoAgents).toggleStyle(.checkbox)
                    Spacer()
                    Button(l.t("common.cancel")) { brain.claudeMd[project.uid] = nil }
                    Button(l.t("pc.claudeMdWrite")) { _ = brain.writeClaudeMd(project, alsoAgents: alsoAgents) }
                        .buttonStyle(.borderedProminent)
                }
            }
            Divider()
            HStack { Text(l.t("pc.git")).font(.subheadline.bold()); Spacer()
                Button { loadGit() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless) }
            if let g = git {
                if !g.repo { Text(l.t("pc.gitNotRepo")).font(.caption).foregroundStyle(.secondary) } else {
                    Text(l.t("run.branch", ["b": g.branch])).font(.caption.monospaced())
                    Text(g.status.isEmpty ? l.t("pc.gitClean") : g.status).font(.caption.monospaced()).foregroundStyle(g.status.isEmpty ? Color.secondary : Color.orange)
                        .lineLimit(8)
                    Text(g.log).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(6)
                }
            }
        }
        .task { loadGit() }
    }

    private func loadGit() {
        let dir = PathRules.expand(project.folder, home: ProjectContext.home())
        guard !project.folder.isEmpty else { git = nil; return }
        Task {
            git = await Task.detached { () -> (Bool, String, String, String) in
                guard Git.isRepo(dir) else { return (false, "", "", "") }
                return (true, Git.branch(dir), Git.status(dir), Git.log(dir, 5))
            }.value
        }
    }
}
