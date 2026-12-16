import SwiftUI
import SwiftData
import FrogCore

/// 🧭 Type a request → the AI analyses it against the project and proposes the next tasks.
struct ProjectAnalyzeTab: View {
    @Environment(ProjectBrain.self) private var brain
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let project: ProjectItem
    @Query(sort: \ProjectLogItem.createdAt, order: .reverse) private var logs: [ProjectLogItem]
    @State private var request = ""
    @State private var shownId: String?

    var body: some View {
        let history = logs.filter { $0.projectId == project.uid && $0.kind == "analysis" && !$0.raw.isEmpty }
        let current = (shownId ?? brain.analysisLog[project.uid]).flatMap { id in history.first { $0.uid == id } } ?? history.first
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(l.t("an.request")).font(.headline)
                    Spacer()
                    if !history.isEmpty {
                        Menu(l.t("an.history", ["n": history.count])) {
                            ForEach(history.prefix(20)) { h in
                                Button(Day.ymd(h.createdAt) + " · " + h.title) { shownId = h.uid }
                            }
                        }
                        .frame(width: 200)
                    }
                }
                Text(l.t("an.hint")).font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $request).font(.body).frame(minHeight: 100)
                    .scrollContentBackground(.hidden).padding(6)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .topLeading) {
                        if request.isEmpty { Text(l.t("an.requestPh")).foregroundStyle(.tertiary).padding(10).allowsHitTesting(false) }
                    }
                HStack {
                    if brain.usableFolder(project) == nil { Text("⚠ " + l.t("an.noFolder")).font(.caption).foregroundStyle(.orange) }
                    Spacer()
                    AiButtons(label: { l.t("an.analyze", ["ai": $0]) }, action: { id in
                        shownId = nil
                        brain.analyze(project, request: request.trimmingCharacters(in: .whitespacesAndNewlines), agent: id)
                    }, disabled: request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || brain.isBusy(project))
                }
                BrainBusy(project: project)
                if let current, let a = brain.analysis(current) {
                    AnalysisResultView(project: project, log: current, analysis: a, request: requestOf(current))
                        .id(current.uid)
                }
            }
        }
        .onAppear {
            if !ui.analyzeRequest.isEmpty { request = ui.analyzeRequest; ui.analyzeRequest = "" }
        }
    }

    /// The original request is the first line of the stored markdown ("› …").
    private func requestOf(_ log: ProjectLogItem) -> String {
        let first = log.body.components(separatedBy: "\n\n").first ?? ""
        return first.hasPrefix("› ") ? String(first.dropFirst(2)) : log.title
    }
}

struct AnalysisResultView: View {
    @Environment(ProjectBrain.self) private var brain
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let project: ProjectItem
    let log: ProjectLogItem
    let analysis: Analysis
    let request: String
    @Query private var tasks: [TaskItem]
    @State private var picked: Set<Int> = []
    @State private var expanded: Set<Int> = []
    @State private var frogToday = true
    @State private var makeMilestones = true
    @State private var answers: [String] = []
    @State private var feedback = ""
    @State private var message: String?
    @State private var initialised = false

    private var existing: Set<String> {
        Set(tasks.filter { $0.projectId == project.uid && $0.parentId == nil }.map { $0.title.lowercased() })
    }

    var body: some View {
        let a = analysis
        let have = existing
        Card(accent: Theme.aiPurple.opacity(0.6)) {
            HStack {
                Text("🧭 " + l.t("an.result")).font(.title3.bold())
                Chip(text: Day.ymd(log.createdAt))
                Spacer()
                Chip(text: l.t("an.total", ["n": a.tasks.count, "m": Fmt.minutes(a.totalMinutes)]), color: Theme.aiPurple)
            }
            Text("› " + request).font(.caption).foregroundStyle(.secondary).lineLimit(4).textSelection(.enabled)
            if !a.goal.isEmpty { (Text(l.t("an.goal")).bold() + Text(a.goal)).textSelection(.enabled) }
            if !a.summary.isEmpty { Text(a.summary).textSelection(.enabled) }
            if !a.firstStep.isEmpty {
                HStack(alignment: .top) {
                    Text("👣").font(.title3)
                    VStack(alignment: .leading) {
                        Text(l.t("an.firstStep")).font(.caption.bold()).foregroundStyle(Theme.orange)
                        Text(a.firstStep)
                    }
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }

            // next tasks
            Text(l.t("an.tasks")).font(.headline).padding(.top, 4)
            ForEach(Array(a.tasks.enumerated()), id: \.offset) { i, t in
                taskRow(i, t, a: a, done: have.contains(t.title.lowercased()))
            }
            if !a.related.isEmpty {
                Text(l.t("an.related")).font(.subheadline.bold())
                ForEach(Array(a.related.enumerated()), id: \.offset) { _, r in
                    Text("• \(r.title)" + (r.note.isEmpty ? "" : " — \(r.note)")).font(.callout).foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 14) {
                Toggle(l.t("an.frogToday"), isOn: $frogToday).toggleStyle(.checkbox)
                    .disabled(a.frog.map { !picked.contains($0) } ?? true)
                if !a.milestones.isEmpty { Toggle(l.t("an.makeMilestones"), isOn: $makeMilestones).toggleStyle(.checkbox) }
                Spacer()
                if let message { Text(message).font(.caption).foregroundStyle(Theme.frog) }
                let mins = picked.reduce(0) { $0 + (a.tasks.indices.contains($1) ? a.tasks[$1].estimateMin : 0) }
                Button(l.t("an.create", ["n": picked.count, "m": Fmt.minutes(mins)])) {
                    let n = brain.createFromAnalysis(project, a, picked: picked, frogToday: frogToday, milestones: makeMilestones)
                    picked = []; message = l.t("pc.tasksCreated", ["n": n])
                }
                .buttonStyle(.borderedProminent).tint(Theme.frog)
                .disabled(picked.isEmpty)
            }

            // details
            DisclosureGroup(l.t("an.details")) {
                VStack(alignment: .leading, spacing: 8) {
                    bullets(l.t("an.scope"), a.scope)
                    bullets(l.t("an.outOfScope"), a.outOfScope)
                    bullets(l.t("pc.assumptions"), a.assumptions)
                    bullets(l.t("an.risks"), a.risks)
                    bullets(l.t("an.milestones"), a.milestones)
                }
                .padding(.top, 4)
            }

            // questions & refine
            if !a.questions.isEmpty {
                Text(l.t("an.questions")).font(.headline).padding(.top, 4)
                ForEach(Array(a.questions.enumerated()), id: \.offset) { i, q in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(i + 1). \(q)").bold()
                        TextField(l.t("pc.answerPh"), text: Binding(get: { i < answers.count ? answers[i] : "" },
                                                                     set: { v in while answers.count <= i { answers.append("") }; answers[i] = v }),
                                  axis: .vertical).lineLimit(1...3).textFieldStyle(.roundedBorder)
                    }
                }
            }
            TextField(l.t("an.feedbackPh"), text: $feedback, axis: .vertical).lineLimit(1...4).textFieldStyle(.roundedBorder)
            AiButtons(label: { l.t("an.reanalyze", ["ai": $0]) }, action: { id in
                let pairs = a.questions.enumerated().compactMap { i, q -> (q: String, a: String)? in
                    let ans = i < answers.count ? answers[i].trimmingCharacters(in: .whitespaces) : ""
                    return ans.isEmpty ? nil : (q: q, a: ans)
                }
                brain.analyze(project, request: request, agent: id, answers: pairs, previous: log, feedback: feedback)
            }, disabled: brain.isBusy(project), prominent: false)
        }
        .onAppear {
            guard !initialised else { return }
            initialised = true
            picked = Set(a.tasks.indices.filter { a.tasks[$0].abcde != "E" && !have.contains(a.tasks[$0].title.lowercased()) })
        }
    }

    @ViewBuilder
    private func taskRow(_ i: Int, _ t: AnalysisTask, a: Analysis, done: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                Toggle("", isOn: Binding(get: { picked.contains(i) }, set: { if $0 { picked.insert(i) } else { picked.remove(i) } }))
                    .toggleStyle(.checkbox).labelsHidden().disabled(done)
                Text("\(i + 1).").font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 22, alignment: .trailing)
                AbcdeBadge(abcde: Abcde(rawValue: t.abcde))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        if a.frog == i { Text("🐸") }
                        Text(t.title).bold().strikethrough(done)
                        if done { Chip(text: l.t("an.exists"), color: Theme.frog) }
                    }
                    HStack(spacing: 6) {
                        Chip(text: Fmt.minutes(t.estimateMin))
                        Chip(text: l.t("an.ie", ["i": t.impact, "e": t.effort]))
                        if !t.dependsOn.isEmpty { Chip(text: l.t("an.after", ["n": t.dependsOn.map { "#\($0 + 1)" }.joined(separator: ", ")]), color: .orange) }
                        if !t.milestone.isEmpty { Chip(text: "🏁 " + t.milestone, color: .blue) }
                        if t.agent != "me" { Chip(text: "🤖 " + (AgentId(rawValue: t.agent)?.displayName ?? t.agent), color: Theme.aiPurple) }
                    }
                    if !t.why.isEmpty { Text(t.why).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if t.agent != "me" {
                    Button(l.t("an.toPrompt")) {
                        ui.composeRequest = ([t.title] + t.steps.map { "- " + $0 }).joined(separator: "\n")
                        ui.projectTab = "compose"
                    }
                    .controlSize(.small).help(l.t("an.toPromptHelp"))
                }
                Button { if expanded.contains(i) { expanded.remove(i) } else { expanded.insert(i) } } label: {
                    Image(systemName: expanded.contains(i) ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.borderless)
            }
            if expanded.contains(i) {
                VStack(alignment: .leading, spacing: 3) {
                    if !t.consequence.isEmpty { (Text(l.t("an.consequence")).bold() + Text(t.consequence)).font(.callout) }
                    ForEach(Array(t.steps.enumerated()), id: \.offset) { n, s in Text("☐ \(s)").font(.callout) }
                }
                .padding(.leading, 64)
            }
        }
        .padding(.vertical, 4)
        .opacity(done ? 0.6 : 1)
    }

    @ViewBuilder
    private func bullets(_ title: String, _ items: [String]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                ForEach(Array(items.enumerated()), id: \.offset) { _, s in Text("• " + s).font(.callout) }
            }
        }
    }
}
