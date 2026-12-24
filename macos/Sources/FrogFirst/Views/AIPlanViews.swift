import SwiftUI
import SwiftData
import FrogCore

/// Shared presentation metadata for CLI/IDE agents (order, icon, accent tint, short label key).
extension AgentId {
    static let cliAgents: [AgentId] = [.claude, .agy, .devin]

    var icon: String {
        switch self {
        case .claude: return "✨"
        case .agy: return "🌀"
        case .devin: return "🧩"
        case .antigravity: return "🛸"
        }
    }

    var tint: Color {
        switch self {
        case .claude: return Theme.aiPurple
        case .agy: return .blue
        case .devin: return .teal
        case .antigravity: return .blue
        }
    }

    var shortNameKey: String {
        switch self {
        case .claude: return "think.claude"
        case .agy: return "think.agy"
        case .devin: return "think.devin"
        case .antigravity: return "think.agy"
        }
    }
}

/// Horizontal wrapping layout that keeps buttons at their natural width and wraps cleanly when space is tight.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrange(proposal: ProposedViewSize(width: bounds.width, height: bounds.height), subviews: subviews)
        for (subview, frame) in zip(subviews, layout.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        let maxWidth = proposal.width ?? .infinity
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if maxWidth > 0, maxWidth.isFinite, size.width > maxWidth {
                size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            }
            if x > 0, x + spacing + size.width > maxWidth {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            if x > 0 { x += spacing }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width
            rowHeight = max(rowHeight, size.height)
            totalWidth = max(totalWidth, x)
        }
        return (CGSize(width: totalWidth, height: y + rowHeight), frames)
    }
}

/// Three buttons for every AI action: Claude, Antigravity (agy) or Devin.
struct AiButtons: View {
    @Environment(AIRunner.self) private var ai
    @Environment(L10n.self) private var l
    let label: (String) -> String // gets the AI name
    let action: (AgentId) -> Void
    var disabled = false
    var prominent = true

    var body: some View {
        FlowLayout(spacing: 8, lineSpacing: 6) {
            ForEach(AgentId.cliAgents, id: \.self) { id in
                let available = ai.agent(id).available
                Button("\(id.icon) \(label(name(id)))") { action(id) }
                    .disabled(disabled || !available)
                    .help(available ? id.displayName : id.displayName + " " + l.t("think.unavailable"))
                    .tint(id.tint)
                    .modifier(Prominent(on: prominent))
            }
        }
    }
    func name(_ id: AgentId) -> String { l.t(id.shortNameKey) }
}

private struct Prominent: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) }
    }
}

/// Which Devin model is used, and whether the signed-in account offers it.
struct DevinModelStatus: View {
    @Environment(AIRunner.self) private var ai
    @Environment(L10n.self) private var l

    var body: some View {
        let model = ai.devinModel
        VStack(alignment: .leading, spacing: 2) {
            switch DevinModels.isListed(model, available: ai.devinModels) {
            case .some(true): Text(l.t("devin.modelOk", ["m": model])).foregroundStyle(Theme.frog)
            case .some(false):
                Text(l.t("devin.modelMissing", ["m": model])).foregroundStyle(.orange)
                Text(DevinModels.similar(to: model, available: ai.devinModels).joined(separator: ", ")).textSelection(.enabled)
            case .none: Text(l.t("devin.modelUnknown", ["m": model])).foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }
}

/// 🩺 checks for all CLI agents.
struct CLICheck: View {
    @Environment(AIRunner.self) private var ai
    @Environment(L10n.self) private var l
    @State private var results: [AgentId: String] = [:]
    @State private var running: Set<AgentId> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 8, lineSpacing: 6) {
                ForEach(AgentId.cliAgents, id: \.self) { id in
                    Button("🩺 " + l.t("think.check", ["ai": l.t(id.shortNameKey)])) { check(id) }
                        .disabled(running.contains(id) || !ai.agent(id).available)
                }
            }
            ForEach(AgentId.cliAgents, id: \.self) { id in
                if running.contains(id) { Text(l.t("claude.checking", ["ai": id.displayName])).font(.caption) }
                if let r = results[id] { Text(r).font(.caption.monospaced()).textSelection(.enabled) }
            }
        }
    }

    private func check(_ id: AgentId) {
        running.insert(id); results[id] = nil
        Task {
            let r = await ai.think(agentId: id, prompt: "Reply with exactly the word OK", timeout: 120)
            let out = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
            results[id] = r.ok
                ? l.t("claude.ok", ["ai": id.displayName, "ms": r.ms, "out": String(out.suffix(60))])
                : l.t("claude.fail", ["ai": id.displayName, "ms": r.ms]) + "\n" + r.error + (r.hint.isEmpty ? "" : "\n" + r.hint)
            running.remove(id)
        }
    }
}

/// ✨ AI review & plan card on Today.
struct AIPlanCard: View {
    @Environment(AppStore.self) private var store
    @Environment(PlanController.self) private var planner
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query(sort: \AIPlanItem.version) private var allPlans: [AIPlanItem]
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]
    @State private var note = ""
    @State private var feedback = ""
    @State private var showFeedback = false
    @State private var expanded = false
    @State private var showRaw = false
    @State private var picked: Set<Int> = []
    @State private var selectedVersion: String?
    @State private var message: String?
    @State private var confirmDelete: AIPlanItem?

    var body: some View {
        let today = Day.ymd()
        let plans = allPlans.filter { $0.date == today }
        let current = selectedVersion.flatMap { id in plans.first { $0.uid == id } }
            ?? plans.last { $0.status == "generating" }
            ?? plans.last { $0.status != "superseded" }
        Card(accent: Theme.aiPurple.opacity(0.6)) {
            HStack {
                Text(l.t("plan.title")).font(.headline)
                Spacer()
                if plans.count > 1 {
                    Picker("", selection: Binding(get: { current?.uid }, set: { selectedVersion = $0 })) {
                        ForEach(plans) { p in Text(l.t("plan.version", ["v": p.version]) + " · " + l.t("plan.st.\(p.status)")).tag(String?.some(p.uid)) }
                    }
                    .labelsHidden().frame(width: 220)
                }
            }
            if let message { Text(message).foregroundStyle(Theme.frog).font(.callout) }
            switch current?.status {
            case nil, "cancelled": askView
            case "generating": generating(current!)
            case "failed": failed(current!)
            case "accepted":
                if expanded { ready(current!) } else { accepted(current!) }
            default: ready(current!)
            }
        }
        .confirmationDialog(l.t("plan.deleteConfirm"), isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                            presenting: confirmDelete) { p in
            Button(l.t("common.delete"), role: .destructive) {
                planner.delete(p); selectedVersion = nil; expanded = false; showFeedback = false; message = nil
            }
        } message: { p in Text(l.t(p.status == "accepted" ? "plan.deleteMsgAccepted" : "plan.deleteMsg")) }
    }

    private func deleteButton(_ p: AIPlanItem) -> some View {
        Button(l.t("plan.delete"), role: .destructive) { confirmDelete = p }
    }

    private var askView: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(l.t("plan.notePh"), text: $note, axis: .vertical).lineLimit(1...3).textFieldStyle(.roundedBorder)
            AiButtons(label: { l.t("plan.ask", ["ai": $0]) }) { id in planner.create(date: Day.ymd(), note: note, agent: id); selectedVersion = nil }
        }
    }

    private func generating(_ p: AIPlanItem) -> some View {
        HStack {
            ProgressView().controlSize(.small)
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(l.t("plan.generating", ["ai": AgentId(rawValue: p.agent)?.displayName ?? p.agent,
                                             "s": Fmt.clock(Int(ctx.date.timeIntervalSince(p.startedAt)))]))
            }
            Spacer()
            Button(l.t("plan.cancel")) { planner.cancel(p) }
        }
    }

    private func failed(_ p: AIPlanItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(l.t("plan.failed")).bold().foregroundStyle(.red)
            Text(p.error).font(.callout.monospaced()).textSelection(.enabled).foregroundStyle(.red)
            if !p.hint.isEmpty { Text(p.hint).font(.callout) }
            DisclosureGroup(l.t("plan.showRaw"), isExpanded: $showRaw) {
                ScrollView { Text(p.raw.isEmpty ? "—" : p.raw).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 200)
            }
            CLICheck()
            HStack {
                AiButtons(label: { l.t("plan.retry", ["ai": $0]) }) { id in planner.create(date: p.date, note: p.note, agent: id); selectedVersion = nil }
                Spacer()
                deleteButton(p)
            }
        }
    }

    private func accepted(_ p: AIPlanItem) -> some View {
        HStack {
            Text(l.t("plan.accepted", ["t": (p.acceptedAt ?? Date()).formatted(date: .omitted, time: .shortened)])).foregroundStyle(Theme.frog)
            if let s = p.plan?.summary, !s.isEmpty { Text("· " + s).lineLimit(1).foregroundStyle(.secondary) }
            Spacer()
            Button(l.t("plan.details")) { expanded = true }
            Button(l.t("plan.remake")) { showFeedback = true; expanded = true }
            deleteButton(p)
        }
    }

    private func title(_ id: String) -> String { tasks.first { $0.uid == id }?.title ?? "?" }

    @ViewBuilder private func ready(_ p: AIPlanItem) -> some View {
        if let plan = p.plan {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    let planAgent = AgentId(rawValue: p.agent)
                    Chip(text: planAgent?.displayName ?? p.agent, color: planAgent?.tint ?? Theme.aiPurple)
                    Chip(text: l.t("plan.trigger.\(p.trigger)"))
                    Chip(text: l.t("plan.total", ["min": Fmt.minutes(plan.totalMinutes)]),
                         color: plan.totalMinutes > store.settings.aiPlanCapacityMin ? .red : .secondary)
                    if plan.totalMinutes > store.settings.aiPlanCapacityMin {
                        Text(l.t("plan.overCapacity", ["cap": Fmt.minutes(store.settings.aiPlanCapacityMin)])).font(.caption).foregroundStyle(.red)
                    }
                    Spacer()
                    if p.status == "accepted" { Button(l.t("plan.hide")) { expanded = false } }
                }
                if !plan.summary.isEmpty { Text(plan.summary) }
                if let f = plan.frog {
                    HStack(alignment: .top) {
                        Text(l.t("plan.frog")).bold()
                        VStack(alignment: .leading) { Text(title(f.task)).bold(); Text(f.reason).font(.caption).foregroundStyle(.secondary) }
                    }
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.frog.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
                Text(l.t("plan.schedule")).font(.subheadline.bold())
                ForEach(plan.schedule, id: \.task) { b in
                    HStack(alignment: .top) {
                        Text("\(b.start)–\(b.end)").font(.callout.monospacedDigit()).frame(width: 100, alignment: .leading)
                        AbcdeBadge(abcde: b.abcde.flatMap(Abcde.init(rawValue:)), rank: b.rank)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title(b.task) + (plan.frog?.task == b.task ? " 🐸" : ""))
                            if !b.reason.isEmpty { Text(b.reason).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Text(String(repeating: "🍅", count: min(b.pomodoros, 8))).font(.caption)
                        if b.autoAdded { Chip(text: l.t("plan.autoAdded")) }
                    }
                }
                HStack(alignment: .top, spacing: 10) {
                    column(l.t("plan.delegate"), plan.delegate.map { (title($0.task) + ($0.agent.map { " → \($0)" } ?? ""), $0.reason) })
                    column(l.t("plan.defer"), plan.deferred.map { (title($0.task), $0.reason) })
                    column(l.t("plan.eliminate"), plan.eliminate.map { (title($0.task), $0.reason) })
                }
                if !plan.goals.isEmpty {
                    Text(l.t("plan.goals")).font(.subheadline.bold())
                    ForEach(plan.goals, id: \.goal) { g in
                        HStack(alignment: .top) {
                            Chip(text: l.t("plan.status.\(g.status)"), color: g.status == "on_track" ? Theme.frog : (g.status == "at_risk" ? .orange : .red))
                            Text(goals.first { $0.uid == g.goal }?.title ?? "?").bold()
                            Text(g.comment).foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                }
                if !plan.risks.isEmpty { bullet(l.t("plan.risks"), plan.risks) }
                if !plan.tips.isEmpty { bullet(l.t("plan.tips"), plan.tips) }
                if !plan.newTasks.isEmpty {
                    Text(l.t("plan.newTasks")).font(.subheadline.bold())
                    ForEach(Array(plan.newTasks.enumerated()), id: \.offset) { i, n in
                        Toggle(isOn: Binding(get: { picked.contains(i) }, set: { if $0 { picked.insert(i) } else { picked.remove(i) } })) {
                            HStack { AbcdeBadge(abcde: Abcde(rawValue: n.abcde)); Text(n.title); Text(Fmt.minutes(n.estimateMin)).foregroundStyle(.secondary)
                                if !n.reason.isEmpty { Text("– " + n.reason).font(.caption).foregroundStyle(.secondary) } }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                if showFeedback {
                    TextField(l.t("plan.feedbackPh"), text: $feedback, axis: .vertical).lineLimit(2...4).textFieldStyle(.roundedBorder)
                    AiButtons(label: { l.t("plan.send", ["ai": $0]) }) { id in
                        planner.regenerate(p, feedback: feedback, agent: id); feedback = ""; showFeedback = false; selectedVersion = nil
                    }
                }
                HStack {
                    if p.status == "ready" {
                        Button(l.t("plan.accept")) {
                            let n = planner.accept(p, newTaskIndexes: picked)
                            message = l.t("plan.applied", ["n": n]); picked = []; expanded = false
                        }
                        .buttonStyle(.borderedProminent).tint(Theme.frog)
                    }
                    if !showFeedback { Button(l.t("plan.regenerate")) { showFeedback = true } }
                    Spacer()
                    deleteButton(p)
                }
            }
        }
    }

    private func column(_ title: String, _ items: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.bold())
            if items.isEmpty { Text(l.t("plan.none")).font(.caption).foregroundStyle(.secondary) }
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                VStack(alignment: .leading, spacing: 1) { Text(it.0).font(.callout); if !it.1.isEmpty { Text(it.1).font(.caption).foregroundStyle(.secondary) } }
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    private func bullet(_ title: String, _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.bold())
            ForEach(items, id: \.self) { Text("• " + $0).font(.callout) }
        }
    }
}

/// ✨ suggestions for one task: current vs suggested with checkboxes, steps with checkboxes.
struct AssistSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(AIRunner.self) private var ai
    @Environment(L10n.self) private var l
    @Environment(\.dismiss) private var dismiss
    @Bindable var task: TaskItem
    let agent: AgentId
    @State private var current: AgentId = .claude
    @State private var result: AIPlanLogic.Assist?
    @State private var error: String?
    @State private var hint = ""
    @State private var raw = ""
    @State private var started = Date()
    @State private var busy = false
    @State private var picked: Set<String> = []
    @State private var pickedSteps: Set<Int> = []
    @State private var key = UUID().uuidString

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(l.t("assist.title")).font(.title2.bold())
            Text(task.title).foregroundStyle(.secondary)
            if busy {
                HStack {
                    ProgressView().controlSize(.small)
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(l.t("assist.thinking", ["ai": current.displayName, "s": Fmt.clock(Int(ctx.date.timeIntervalSince(started)))]))
                    }
                    Spacer()
                    Button(l.t("common.cancel")) { ai.cancelThink(key) }
                }
            } else if let error {
                Text(l.t("assist.failed")).bold().foregroundStyle(.red)
                Text(error).font(.callout.monospaced()).foregroundStyle(.red).textSelection(.enabled)
                if !hint.isEmpty { Text(hint) }
                if !raw.isEmpty { ScrollView { Text(raw).font(.caption.monospaced()).textSelection(.enabled) }.frame(maxHeight: 120) }
            } else if let r = result {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow { Text(""); Text(l.t("assist.field")).bold(); Text(l.t("assist.current")).bold(); Text(l.t("assist.suggested")).bold() }
                    row("abcde", "ABCDE", task.abcde?.rawValue ?? "—", r.abcde?.rawValue)
                    row("impact", l.t("task.impact"), "\(task.impact)", r.impact.map(String.init))
                    row("effort", l.t("task.effort"), "\(task.effort)", r.effort.map(String.init))
                    row("estimate", l.t("task.estimate"), task.estimateMin.map(String.init) ?? "—", r.estimateMin.map(String.init))
                    row("consequence", l.t("task.consequence"), task.consequence.isEmpty ? "—" : task.consequence, r.consequence.isEmpty ? nil : r.consequence)
                }
                if !r.steps.isEmpty {
                    Text(l.t("assist.steps")).bold()
                    ForEach(Array(r.steps.enumerated()), id: \.offset) { i, s in
                        Toggle(s, isOn: Binding(get: { pickedSteps.contains(i) }, set: { if $0 { pickedSteps.insert(i) } else { pickedSteps.remove(i) } }))
                            .toggleStyle(.checkbox)
                    }
                }
                if !r.reasoning.isEmpty { Text(l.t("assist.reasoning") + ": " + r.reasoning).font(.callout).foregroundStyle(.secondary) }
            }
            AiButtons(label: { l.t("assist.askAgain", ["ai": $0]) }, action: { run($0) }, disabled: busy, prominent: false)
            HStack {
                Spacer()
                Button(l.t("common.close")) { if busy { ai.cancelThink(key) }; dismiss() }.keyboardShortcut(.cancelAction)
                Button(l.t("assist.applySel")) { apply() }.keyboardShortcut(.defaultAction)
                    .disabled(result == nil || (picked.isEmpty && pickedSteps.isEmpty))
            }
        }
        .padding(22)
        .frame(width: 640)
        .onAppear { run(agent) }
    }

    @ViewBuilder private func row(_ id: String, _ label: String, _ cur: String, _ sug: String?) -> some View {
        GridRow {
            Toggle("", isOn: Binding(get: { picked.contains(id) }, set: { if $0 { picked.insert(id) } else { picked.remove(id) } }))
                .toggleStyle(.checkbox).labelsHidden().disabled(sug == nil)
            Text(label)
            Text(cur).foregroundStyle(.secondary).lineLimit(3)
            Text(sug ?? "—").foregroundStyle(sug != nil && sug != cur ? Theme.aiPurple : .secondary).lineLimit(3)
        }
    }

    private func run(_ id: AgentId) {
        current = id; busy = true; error = nil; result = nil; started = Date(); key = UUID().uuidString
        let goal = task.goalId.flatMap { gid in store.all(GoalItem.self).first { $0.uid == gid } }
        let steps = store.all(TaskItem.self).filter { $0.parentId == task.uid }.map(\.title)
        let prompt = AIPlanLogic.assistPrompt(title: task.title, description: task.details, goalTitle: goal?.title, goalPriority: goal?.priority,
                                              keyArea: task.keyArea, due: task.dueDate, abcde: task.abcde, impact: task.impact, effort: task.effort,
                                              estimateMin: task.estimateMin, consequence: task.consequence, existingSteps: steps,
                                              pomodoroMin: store.settings.pomodoroWork, language: store.settings.language)
        let k = key
        Task {
            let r = await ai.think(agentId: id, prompt: prompt, model: ai.defaultModel(for: id), timeout: 600, key: k)
            guard k == key else { return }
            busy = false; raw = r.output
            if !r.ok { error = r.error; hint = r.hint; return }
            do {
                let a = AIPlanLogic.normalizeAssist(try AIPlanLogic.extractJSON(r.output))
                result = a
                var p: Set<String> = []
                if a.abcde != nil && a.abcde != task.abcde { p.insert("abcde") }
                if a.impact != nil && a.impact != task.impact { p.insert("impact") }
                if a.effort != nil && a.effort != task.effort { p.insert("effort") }
                if a.estimateMin != nil && a.estimateMin != task.estimateMin { p.insert("estimate") }
                if !a.consequence.isEmpty && a.consequence != task.consequence { p.insert("consequence") }
                picked = p
                pickedSteps = Set(a.steps.indices)
            } catch { self.error = error.localizedDescription }
        }
    }

    private func apply() {
        guard let r = result else { return }
        if picked.contains("abcde"), let a = r.abcde { task.abcde = a }
        if picked.contains("impact"), let v = r.impact { task.impact = v }
        if picked.contains("effort"), let v = r.effort { task.effort = v }
        if picked.contains("estimate"), let v = r.estimateMin { task.estimateMin = v }
        if picked.contains("consequence") { task.consequence = r.consequence }
        for i in pickedSteps.sorted() where i < r.steps.count {
            store.newTask(title: r.steps[i], parentId: task.uid, estimateMin: store.settings.pomodoroWork)
        }
        task.updatedAt = Date()
        store.save()
        dismiss()
    }
}
