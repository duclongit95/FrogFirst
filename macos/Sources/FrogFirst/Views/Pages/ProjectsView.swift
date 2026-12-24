import SwiftUI
import SwiftData
import AppKit
import FrogCore

/// Projects page: list of projects, or one project's detail when `ui.project` is set.
struct ProjectsView: View {
    @Environment(UIState.self) private var ui
    @Query(sort: \ProjectItem.createdAt) private var projects: [ProjectItem]
    var body: some View {
        if let id = ui.project, let p = projects.first(where: { $0.uid == id }) {
            ProjectDetailView(project: p).id(id)
        } else {
            ProjectListView()
        }
    }
}

struct ProjectListView: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(AIRunner.self) private var ai
    @Environment(L10n.self) private var l
    @Query(sort: \ProjectItem.createdAt) private var projects: [ProjectItem]
    @Query private var tasks: [TaskItem]
    @Query private var logs: [TimeLogItem]
    @State private var showArchived = false

    var body: some View {
        let shown = projects.filter { showArchived || $0.status != "archived" }
            .sorted { (rank($0.status), $1.lastActivityAt) < (rank($1.status), $0.lastActivityAt) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom) {
                    PageHeader(page: .projects)
                    Spacer()
                    Toggle(l.t("proj.status.archived"), isOn: $showArchived).toggleStyle(.checkbox)
                    Button(l.t("proj.new")) { create() }.buttonStyle(.borderedProminent)
                }
                if shown.isEmpty { EmptyHint(text: l.t("proj.empty")) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(shown) { p in ProjectCard(project: p, tasks: tasks, logs: logs).onTapGesture { ui.project = p.uid; ui.projectTab = "overview" } }
                }
            }
            .padding(24)
        }
    }

    private func rank(_ s: String) -> Int { ["active": 0, "paused": 1, "done": 2, "archived": 3][s] ?? 4 }

    private func create() {
        let folder = ai.pickFolder(start: store.settings.defaultWorkdir)
        let name = folder.map { ($0 as NSString).lastPathComponent } ?? l.t("proj.name")
        let p = store.newProject(name: name, folder: folder ?? "")
        ui.project = p.uid
        ui.projectTab = "overview"
    }
}

/// Days since the project's last activity (task change, run, log, prompt).
func stalledDays(_ p: ProjectItem, now: Date = Date()) -> Int {
    Int(now.timeIntervalSince(p.lastActivityAt) / 86400)
}

struct ProjectCard: View {
    @Environment(L10n.self) private var l
    let project: ProjectItem
    let tasks: [TaskItem]
    let logs: [TimeLogItem]

    var body: some View {
        let mine = tasks.filter { $0.projectId == project.uid && $0.parentId == nil }
        let open = mine.filter { $0.status.isOpen }.count
        let done = mine.filter { $0.status == .done }.count
        let ids = Set(tasks.filter { $0.projectId == project.uid }.map(\.uid))
        let ws = Day.parse(Day.weekStart(Day.ymd())) ?? Date()
        let week = Int(logs.filter { $0.start >= ws && $0.taskId.map(ids.contains) == true }
            .reduce(0.0) { $0 + Reports.logMinutes(start: $1.start, end: $1.end) }.rounded())
        let stalled = project.status == "active" ? stalledDays(project) : 0
        Card(accent: Color(hex: project.color).opacity(0.6)) {
            HStack(alignment: .top) {
                Text(project.icon).font(.title)
                VStack(alignment: .leading, spacing: 3) {
                    Text(project.name).font(.headline).lineLimit(2)
                    if !project.folder.isEmpty { Text(project.folder).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                RiskChip(risk: project.risk)
            }
            if !project.details.isEmpty { Text(project.details).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
            ProgressView(value: Double(done), total: Double(max(1, mine.count))).tint(Color(hex: project.color))
            HStack(spacing: 8) {
                Chip(text: l.t("proj.status.\(project.status)"))
                Text(l.t("proj.openTasks", ["n": open])).font(.caption)
                if week > 0 { Text("· " + l.t("proj.weekTime", ["t": Fmt.minutes(week)])).font(.caption).foregroundStyle(.secondary) }
                Spacer()
                if stalled >= 7 { Text(l.t("proj.stalled", ["n": stalled])).font(.caption).foregroundStyle(.orange) }
                if !project.inbox.isEmpty { Text("📥 \(project.inbox.count)").font(.caption) }
            }
        }
        .contentShape(Rectangle())
    }
}

struct RiskChip: View {
    @Environment(L10n.self) private var l
    let risk: String
    var body: some View {
        let c: Color = risk == "production" ? .red : (risk == "lab" ? .green : .blue)
        Chip(text: risk == "production" ? "⚠ Production" : l.t("proj.risk.\(risk)"), color: c)
    }
}

struct ProjectDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Bindable var project: ProjectItem
    @State private var confirmDelete = false

    static let tabs = ["overview", "analyze", "tasks", "board", "milestones", "compose", "library", "log"]

    var body: some View {
        @Bindable var ui = ui
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button { ui.project = nil } label: { Image(systemName: "chevron.left") }.help(l.t("common.back"))
                Text(project.icon).font(.largeTitle)
                VStack(alignment: .leading, spacing: 2) {
                    TextField(l.t("proj.name"), text: $project.name).font(.title.bold()).textFieldStyle(.plain)
                    HStack(spacing: 8) {
                        RiskChip(risk: project.risk)
                        Chip(text: l.t("proj.status.\(project.status)"))
                        if !project.folder.isEmpty {
                            Text(project.folder).font(.caption.monospaced()).foregroundStyle(.secondary)
                            Button(l.t("proj.openFinder")) { FolderActions.finder(project.folder) }.controlSize(.small)
                            Button(l.t("proj.openTerminal")) { FolderActions.terminal(project.folder) }.controlSize(.small)
                        }
                    }
                }
                Spacer()
                Button(l.t("common.newTask")) { ui.newTask = NewTaskRequest(projectId: project.uid) }.buttonStyle(.borderedProminent)
                Menu {
                    Button(l.t("common.delete"), role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).frame(width: 30)
            }
            Picker("", selection: $ui.projectTab) {
                ForEach(Self.tabs, id: \.self) { Text(l.t("proj.tab.\($0)")).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            Group {
                switch ui.projectTab {
                case "tasks": ProjectTasksTab(project: project)
                case "board": ProjectBoardTab(project: project)
                case "milestones": ProjectMilestonesTab(project: project)
                case "analyze": ProjectAnalyzeTab(project: project)
                case "compose": ProjectComposeTab(project: project)
                case "library": ProjectLibraryTab(project: project)
                case "log": ProjectLogTab(project: project)
                default: ProjectOverviewTab(project: project)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(24)
        .onChange(of: project.name) { project.updatedAt = Date(); store.save() }
        .confirmationDialog(l.t("proj.deleteConfirm", ["title": project.name]), isPresented: $confirmDelete) {
            Button(l.t("common.delete"), role: .destructive) { ui.project = nil; store.deleteProject(project) }
        }
    }
}

enum FolderActions {
    static func url(_ folder: String) -> URL {
        URL(fileURLWithPath: PathRules.expand(folder, home: FileManager.default.homeDirectoryForCurrentUser.path))
    }
    static func finder(_ folder: String) { NSWorkspace.shared.open(url(folder)) }
    static func terminal(_ folder: String) {
        NSWorkspace.shared.open([url(folder)], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                                configuration: NSWorkspace.OpenConfiguration())
    }
}

// MARK: - Overview

struct ProjectOverviewTab: View {
    @Environment(AppStore.self) private var store
    @Environment(AIRunner.self) private var ai
    @Environment(ProjectBrain.self) private var brain
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Bindable var project: ProjectItem
    @Query(sort: \GoalItem.createdAt) private var goals: [GoalItem]
    @State private var previewNotes = true
    @State private var newLink = ""
    private let colors = ["#2563EB", "#3FA34D", "#8B5CF6", "#F59E0B", "#DC2626", "#0EA5E9", "#EC4899", "#6B7280"]
    private let icons = ["📁", "🛠", "☁️", "🔐", "🌐", "📜", "🎓", "💡", "📊", "🤖"]

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    Card {
                        HStack(alignment: .top) {
                            SectionTitle(text: l.t("proj.desc"))
                            Spacer()
                            AiButtons(label: { l.t("proj.describe", ["ai": $0]) }, action: { brain.describe(project, agent: $0) },
                                      disabled: brain.isBusy(project) || brain.usableFolder(project) == nil, prominent: false)
                                .controlSize(.small)
                        }
                        if brain.usableFolder(project) == nil {
                            Text(l.t("proj.describeNeedsFolder")).font(.caption).foregroundStyle(.secondary)
                        } else if project.details.isEmpty && project.notes.isEmpty && !brain.isBusy(project) {
                            Text(l.t("proj.describeHint")).font(.caption).foregroundStyle(.secondary)
                        }
                        if brain.busy[project.uid]?.what == "describe" || brain.errors[project.uid] != nil { BrainBusy(project: project) }
                        if let d = brain.describeProposal[project.uid] { DescribeProposalView(project: project, proposal: d) }
                        TextField("", text: $project.details, axis: .vertical).lineLimit(2...5).textFieldStyle(.roundedBorder)
                        HStack {
                            Text(l.t("proj.notes")).font(.subheadline.bold())
                            Spacer()
                            Picker("", selection: $previewNotes) {
                                Text(l.t("proj.preview")).tag(true); Text(l.t("proj.editMode")).tag(false)
                            }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 140)
                        }
                        if previewNotes && !project.notes.isEmpty {
                            MarkdownView(text: project.notes).padding(10)
                                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                                .onTapGesture(count: 2) { previewNotes = false }
                        } else {
                            TextEditor(text: $project.notes).font(.body.monospaced()).frame(minHeight: 180)
                                .scrollContentBackground(.hidden).padding(6)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    ProjectInboxCard(project: project)
                    ProjectAIToolsCard(project: project)
                }
                VStack(alignment: .leading, spacing: 14) {
                    Card {
                        LabeledContent(l.t("proj.folder")) {
                            HStack {
                                TextField("~/Desktop/Projects/…", text: $project.folder).font(.caption.monospaced()).textFieldStyle(.roundedBorder)
                                Button(l.t("ai.pick")) {
                                    if let f = ai.pickFolder(start: project.folder.isEmpty ? store.settings.defaultWorkdir : project.folder) {
                                        project.folder = f; store.save(); brain.autoDescribeIfEmpty(project)
                                    }
                                }
                                    .controlSize(.small)
                            }
                        }
                        Picker(l.t("proj.status"), selection: $project.status) {
                            ForEach(["active", "paused", "done", "archived"], id: \.self) { Text(l.t("proj.status.\($0)")).tag($0) }
                        }
                        Picker(l.t("proj.risk"), selection: $project.risk) {
                            ForEach(["lab", "internal", "production"], id: \.self) { Text(l.t("proj.risk.\($0)")).tag($0) }
                        }
                        if project.risk == "production" { Text(l.t("proj.riskHint.production")).font(.caption).foregroundStyle(.red) }
                        Picker(l.t("proj.goal"), selection: $project.goalId) {
                            Text(l.t("common.noGoal")).tag(String?.none)
                            ForEach(goals) { Text($0.title).tag(String?.some($0.uid)) }
                        }
                        LabeledContent(l.t("proj.icon")) {
                            HStack(spacing: 4) { ForEach(icons, id: \.self) { i in Text(i).padding(2)
                                .background(project.icon == i ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 4))
                                .onTapGesture { project.icon = i } } }
                        }
                        LabeledContent(l.t("proj.color")) {
                            HStack { ForEach(colors, id: \.self) { c in
                                Circle().fill(Color(hex: c)).frame(width: 18, height: 18)
                                    .overlay(Circle().strokeBorder(.primary, lineWidth: project.color == c ? 2 : 0))
                                    .onTapGesture { project.color = c } } }
                        }
                    }
                    Card {
                        SectionTitle(text: l.t("proj.links"))
                        ForEach(project.links, id: \.self) { link in
                            HStack {
                                if let u = URL(string: link), u.scheme != nil { Link(link, destination: u).lineLimit(1) } else { Text(link).lineLimit(1) }
                                Spacer()
                                Button { project.links.removeAll { $0 == link } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                            }
                            .font(.callout)
                        }
                        TextField("https://…", text: $newLink).textFieldStyle(.roundedBorder).onSubmit {
                            let s = newLink.trimmingCharacters(in: .whitespaces)
                            if !s.isEmpty && !project.links.contains(s) { project.links.append(s) }
                            newLink = ""
                        }
                        SectionTitle(text: l.t("proj.attachments"))
                        ForEach(project.attachments, id: \.self) { f in
                            HStack {
                                Image(systemName: "doc")
                                Text((f as NSString).lastPathComponent).lineLimit(1).help(f)
                                Spacer()
                                Button { NSWorkspace.shared.open(URL(fileURLWithPath: f)) } label: { Image(systemName: "arrow.up.forward.square") }
                                    .buttonStyle(.borderless)
                                Button { project.attachments.removeAll { $0 == f } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                            }
                            .font(.callout)
                        }
                        Button(l.t("proj.addFile")) { addFiles() }
                    }
                }
                .frame(width: 380)
            }
        }
        .onAppear { brain.autoDescribeIfEmpty(project) }
        .onDisappear { project.updatedAt = Date(); store.save() }
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        for u in panel.urls where !project.attachments.contains(u.path) { project.attachments.append(u.path) }
        store.save()
    }
}

/// AI proposal for description + notes when the fields already had text: preview and apply.
struct DescribeProposalView: View {
    @Environment(ProjectBrain.self) private var brain
    @Environment(L10n.self) private var l
    let project: ProjectItem
    let proposal: (description: String, notes: String)
    @State private var useDesc = true
    @State private var useNotes = true
    @State private var showDiff = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("✨ " + l.t("proj.describeProposal")).font(.subheadline.bold())
            if !proposal.description.isEmpty {
                Toggle(isOn: $useDesc) { Text(proposal.description).font(.callout) }.toggleStyle(.checkbox)
            }
            if !proposal.notes.isEmpty {
                Toggle(l.t("proj.describeNotes"), isOn: $useNotes).toggleStyle(.checkbox)
                Picker("", selection: $showDiff) { Text(l.t("proj.preview")).tag(false); Text(l.t("proj.diff")).tag(true) }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                ScrollView {
                    if showDiff {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(ProjectAI.lineDiff(project.notes, proposal.notes).enumerated()), id: \.offset) { _, line in
                                Text(line).font(.caption.monospaced())
                                    .foregroundStyle(line.hasPrefix("+ ") ? Color.green : line.hasPrefix("- ") ? Color.red : Color.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    } else { MarkdownView(text: proposal.notes) }
                }
                .padding(8).frame(maxHeight: 320)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack {
                Button(l.t("proj.describeApply")) { brain.applyDescribe(project, proposal, description: useDesc, notes: useNotes) }
                    .buttonStyle(.borderedProminent).tint(Theme.aiPurple).disabled(!useDesc && !useNotes)
                Button(l.t("proj.describeDiscard")) { brain.describeProposal[project.uid] = nil }
            }
        }
        .padding(10)
        .background(Theme.aiPurple.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// 📥 quick-captured notes waiting to become tasks or prompts.
struct ProjectInboxCard: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Bindable var project: ProjectItem
    var body: some View {
        if !project.inbox.isEmpty {
            Card(accent: Theme.orange.opacity(0.5)) {
                HStack {
                    SectionTitle(text: l.t("proj.inbox"))
                    Spacer()
                    if project.inbox.count > 1 {
                        Button(l.t("proj.analyzeInbox")) {
                            ui.analyzeRequest = project.inbox.map { "- " + $0 }.joined(separator: "\n")
                            project.inbox.removeAll(); store.save(); ui.projectTab = "analyze"
                        }.controlSize(.small)
                    }
                }
                ForEach(Array(project.inbox.enumerated()), id: \.offset) { i, item in
                    HStack(alignment: .top) {
                        Text(item).font(.callout)
                        Spacer()
                        Button(l.t("proj.toTask")) {
                            store.newTask(title: item, projectId: project.uid); project.inbox.remove(at: i); store.save()
                        }.controlSize(.small)
                        Button(l.t("proj.toAnalyze")) {
                            ui.analyzeRequest = item; project.inbox.remove(at: i); store.save(); ui.projectTab = "analyze"
                        }.controlSize(.small)
                        Button(l.t("proj.toCompose")) {
                            ui.composeRequest = item; project.inbox.remove(at: i); store.save(); ui.projectTab = "compose"
                        }.controlSize(.small)
                        Button { project.inbox.remove(at: i); store.save() } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
                    }
                }
            }
        }
    }
}

// MARK: - Tasks / Board / Milestones / Log

struct ProjectTasksTab: View {
    @Environment(AppStore.self) private var store
    @Environment(L10n.self) private var l
    let project: ProjectItem
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]
    @State private var quick = ""
    @State private var showDone = false

    var body: some View {
        let board = Board(tasks: tasks, goals: goals, settings: store.settings)
        let mine = tasks.filter { $0.projectId == project.uid && $0.parentId == nil }
        let open = board.sortAbcde(mine.filter { $0.status.isOpen })
        let done = mine.filter { $0.status == .done }.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                TextField(l.t("task.quickAdd", ["letter": "B"]), text: $quick).textFieldStyle(.roundedBorder)
                    .onSubmit {
                        let s = quick.trimmingCharacters(in: .whitespaces)
                        if !s.isEmpty { store.newTask(title: s, abcde: .B, projectId: project.uid) }
                        quick = ""
                    }
                    .padding(.bottom, 8)
                ForEach(open) { TaskRow(task: $0, board: board) }
                if open.isEmpty { EmptyHint(text: "—") }
                Toggle(l.t("filter.done") + " (\(done.count))", isOn: $showDone).toggleStyle(.checkbox).padding(.top, 8)
                if showDone { ForEach(done) { TaskRow(task: $0, board: board, compact: true) } }
            }
        }
    }
}

struct ProjectBoardTab: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let project: ProjectItem
    @Query private var tasks: [TaskItem]
    static let columns: [TaskStatus] = [.todo, .doing, .ai_running, .review, .done]

    var body: some View {
        let mine = tasks.filter { $0.projectId == project.uid && $0.parentId == nil && $0.status != .archived }
        VStack(alignment: .leading, spacing: 6) {
            Text(l.t("proj.kanbanHint")).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 10) {
                ForEach(Self.columns, id: \.self) { st in
                    BoardColumn(status: st, tasks: mine.filter { $0.status == st }
                        .sorted { (st == .done ? -($0.completedAt ?? .distantPast).timeIntervalSince1970 : $0.order) <
                                  (st == .done ? -($1.completedAt ?? .distantPast).timeIntervalSince1970 : $1.order) }) { id in
                        guard let t = mine.first(where: { $0.uid == id }), t.status != st else { return }
                        if st == .done { store.setDone(t, true) } else {
                            if t.status == .done { t.completedAt = nil }
                            t.status = st; store.touch(t)
                        }
                    }
                }
            }
        }
    }
}

private struct BoardColumn: View {
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let status: TaskStatus
    let tasks: [TaskItem]
    let onDrop: (String) -> Void
    @State private var targeted = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text(l.t("status.\(status.rawValue)")).font(.headline); Spacer(); Text("\(tasks.count)").foregroundStyle(.secondary) }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(tasks) { t in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { AbcdeBadge(abcde: t.abcde, rank: t.abcdeRank); Spacer()
                                if let e = t.estimateMin { Text(Fmt.minutes(e)).font(.caption2).foregroundStyle(.secondary) } }
                            Text(t.title).font(.callout).lineLimit(3).strikethrough(t.status == .done)
                            if let d = t.dueDate { DueLabel(due: d, urgent: false) }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.abcde(t.abcde).opacity(0.5)))
                        .onTapGesture { ui.open(t) }
                        .draggable(t.uid)
                    }
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.primary.opacity(targeted ? 0.12 : 0.04), in: RoundedRectangle(cornerRadius: 10))
        .dropDestination(for: String.self) { ids, _ in ids.forEach(onDrop); return true } isTargeted: { targeted = $0 }
    }
}

struct ProjectMilestonesTab: View {
    @Environment(AppStore.self) private var store
    @Environment(L10n.self) private var l
    let project: ProjectItem
    @Query(sort: \MilestoneItem.order) private var all: [MilestoneItem]
    @State private var title = ""
    var body: some View {
        let mine = all.filter { $0.projectId == project.uid }
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField(l.t("proj.milestonePh"), text: $title).textFieldStyle(.roundedBorder).onSubmit(add)
                    Button(l.t("proj.milestoneAdd"), action: add)
                }
                ForEach(mine) { m in MilestoneRow(m: m) }
                if mine.isEmpty { EmptyHint(text: "—") }
            }
        }
    }
    private func add() {
        let s = title.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return }
        let m = MilestoneItem(projectId: project.uid, title: s)
        m.order = Double(all.filter { $0.projectId == project.uid }.count)
        store.context.insert(m); store.touchProject(project.uid); store.save()
        title = ""
    }
}

private struct MilestoneRow: View {
    @Environment(AppStore.self) private var store
    @Bindable var m: MilestoneItem
    var body: some View {
        HStack {
            Button { m.done.toggle(); store.save() } label: {
                Image(systemName: m.done ? "flag.checkered.circle.fill" : "flag.circle").font(.title3)
                    .foregroundStyle(m.done ? Theme.frog : .secondary)
            }
            .buttonStyle(.plain)
            TextField("", text: $m.title).textFieldStyle(.plain).strikethrough(m.done)
            Spacer()
            OptionalDatePicker(date: $m.due, withTime: false)
            if let d = m.due, !m.done, d < Date() { Text("⚠").foregroundStyle(.red) }
            Button { store.context.delete(m); store.save() } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
        }
        .padding(8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct ProjectLogTab: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let project: ProjectItem
    @Query(sort: \ProjectLogItem.createdAt, order: .reverse) private var all: [ProjectLogItem]
    @State private var note = ""
    var body: some View {
        let mine = all.filter { $0.projectId == project.uid }
        VStack(alignment: .leading, spacing: 8) {
            TextField(l.t("proj.logAdd"), text: $note, axis: .vertical).lineLimit(1...4).textFieldStyle(.roundedBorder)
                .onSubmit {
                    let s = note.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !s.isEmpty { store.addLog(project.uid, kind: "note", title: "", body: s) }
                    note = ""
                }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(mine) { e in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Chip(text: l.t("proj.log.\(e.kind)"), color: e.kind == "run" ? Theme.aiPurple : (e.kind == "review" ? Theme.orange : .secondary))
                                if !e.title.isEmpty { Text(e.title).bold() }
                                Spacer()
                                Text(e.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                if let r = e.runId { Button(l.t("ai.open")) { ui.viewRun = r }.controlSize(.small) }
                                Button { store.context.delete(e); store.save() } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                            }
                            MarkdownView(text: e.body)
                        }
                        .padding(12)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                    }
                    if mine.isEmpty { EmptyHint(text: "—") }
                }
            }
        }
    }
}

