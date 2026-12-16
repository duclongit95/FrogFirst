import SwiftUI
import SwiftData
import FrogCore

/// Task drawer: every field of a task, sub-tasks (salami slicing) and quick actions.
struct TaskInspector: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Environment(PomodoroController.self) private var pomo
    @Bindable var task: TaskItem
    let board: Board
    @State private var newSub = ""
    @Query(sort: \ProjectItem.createdAt) private var projects: [ProjectItem]
    @State private var confirmDelete = false

    var body: some View {
        let a = board.a(task)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(l.t("task.editTitle")).font(.headline)
                    Spacer()
                    Button { ui.inspected = nil } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
                        .keyboardShortcut(.cancelAction)
                }
                TextField(l.t("task.title"), text: $task.title, axis: .vertical)
                    .font(.title3.weight(.semibold)).textFieldStyle(.plain)
                actions
                AiButtons(label: { l.t("task.aiAssist", ["ai": $0]) }, action: { ui.assist = AssistRequest(taskId: task.uid, agent: $0) },
                          prominent: false)
                    .controlSize(.small)
                if let a {
                    HStack(spacing: 6) {
                        Chip(text: "\(l.t("task.value")) \(String(format: "%.2f", a.value))", color: Theme.orange)
                        if a.top20 { Chip(text: "★ " + l.t("task.top20"), color: Theme.orange) }
                        if a.urgent { Chip(text: l.t("task.urgent"), color: .red) }
                        Chip(text: l.t("status.\(task.statusRaw)"))
                    }
                }
                Divider()
                field(l.t("task.abcde")) {
                    HStack {
                        Picker("", selection: Binding(get: { task.abcde }, set: { task.abcde = $0; changed() })) {
                            Text(l.t("abcde.none")).tag(Abcde?.none)
                            ForEach(Abcde.allCases, id: \.self) { x in Text(l.t("abcde.\(x.rawValue)")).tag(Abcde?.some(x)) }
                        }
                        .labelsHidden()
                        Text(l.t("task.rank"))
                        TextField("", value: Binding(get: { task.abcdeRank }, set: { task.abcdeRank = $0.flatMap { $0 >= 1 ? $0 : nil }; changed() }),
                                  format: .number)
                            .frame(width: 44)
                    }
                }
                if let x = task.abcde { Text(l.t("abcde.hint\(x.rawValue)")).font(.caption).foregroundStyle(.secondary) }
                field(l.t("task.consequence")) {
                    TextField("", text: $task.consequence, axis: .vertical).lineLimit(2...4)
                }
                field("\(l.t("task.impact")): \(task.impact)") {
                    Slider(value: Binding(get: { Double(task.impact) }, set: { task.impact = Int($0); changed() }), in: 1...10, step: 1)
                }
                field("\(l.t("task.effort")): \(task.effort)") {
                    Slider(value: Binding(get: { Double(task.effort) }, set: { task.effort = Int($0); changed() }), in: 1...10, step: 1)
                }
                field(l.t("task.goal")) {
                    Picker("", selection: Binding(get: { task.goalId }, set: { setGoal($0) })) {
                        Text(l.t("common.noGoal")).tag(String?.none)
                        ForEach(board.goals.filter { $0.status == "active" || $0.uid == task.goalId }) { g in
                            Text(g.title).tag(String?.some(g.uid))
                        }
                    }
                    .labelsHidden()
                }
                field(l.t("proj.project")) {
                    Picker("", selection: Binding(get: { task.projectId }, set: { task.projectId = $0; changed(); store.touchProject($0) })) {
                        Text(l.t("proj.none")).tag(String?.none)
                        ForEach(projects.filter { $0.status != "archived" || $0.uid == task.projectId }) { p in
                            Text(p.icon + " " + p.name).tag(String?.some(p.uid))
                        }
                    }
                    .labelsHidden()
                }
                field(l.t("task.keyArea")) {
                    Picker("", selection: $task.keyArea) {
                        Text("—").tag("")
                        ForEach(kras, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                }
                HStack(alignment: .top, spacing: 12) {
                    field(l.t("task.dueDate")) { OptionalDatePicker(date: $task.dueDate, withTime: true) }
                    field(l.t("task.plannedDate")) {
                        OptionalDatePicker(date: Binding(get: { task.plannedDate.flatMap(Day.parse) },
                                                         set: { task.plannedDate = $0.map { Day.ymd($0) }; changed() }), withTime: false)
                    }
                }
                HStack(alignment: .top, spacing: 12) {
                    field(l.t("task.estimate")) {
                        TextField("", value: Binding(get: { task.estimateMin }, set: { task.estimateMin = $0.flatMap { $0 > 0 ? $0 : nil }; changed() }),
                                  format: .number).frame(width: 80)
                    }
                    field(l.t("task.timeBlock")) {
                        HStack(spacing: 4) {
                            HMField(value: $task.blockStart)
                            Text("–")
                            HMField(value: $task.blockEnd)
                        }
                    }
                }
                field(l.t("task.quadrant")) {
                    Picker("", selection: Binding(get: { task.quadrant }, set: { task.quadrant = $0; changed() })) {
                        Text(l.t("quadrant.auto", ["q": a?.suggestedQuadrant.rawValue ?? "—"])).tag(Quadrant?.none)
                        ForEach(Quadrant.allCases, id: \.self) { q in Text("\(q.rawValue) – \(l.t("quadrant.\(q.rawValue)"))").tag(Quadrant?.some(q)) }
                    }
                    .labelsHidden()
                }
                field(l.t("task.description")) {
                    TextEditor(text: $task.details).frame(minHeight: 70).font(.body)
                        .scrollContentBackground(.hidden).padding(4)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                }
                subtasks
                AiHistory(taskId: task.uid)
                Divider()
                HStack {
                    Button(l.t("task.archive")) { store.archive(task) }
                    Spacer()
                    Button(l.t("common.delete"), role: .destructive) { confirmDelete = true }
                }
            }
            .padding(16)
        }
        .onChange(of: task.title) { changed() }
        .onChange(of: task.consequence) { changed() }
        .onChange(of: task.details) { changed() }
        .onChange(of: task.keyArea) { changed() }
        .onChange(of: task.dueDate) { changed() }
        .onChange(of: task.blockStart) { changed() }
        .onChange(of: task.blockEnd) { changed() }
        .confirmationDialog(l.t("task.deleteConfirm", ["title": task.title]), isPresented: $confirmDelete) {
            Button(l.t("common.delete"), role: .destructive) { ui.inspected = nil; store.deleteTask(task) }
        }
    }

    private var kras: [String] {
        var list = store.settings.keyAreas
        if !task.keyArea.isEmpty && !list.contains(task.keyArea) { list.append(task.keyArea) }
        return list
    }

    private var actions: some View {
        let running = store.runningLog?.taskId == task.uid
        return VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 6) {
            Button(task.status == .done ? l.t("task.reopen") : "✓ " + l.t("task.markDone")) { store.setDone(task, task.status != .done) }
            Button(task.frogDate == board.today ? l.t("task.unsetFrog") : "🐸") {
                if task.frogDate == board.today { store.unsetFrog(task) } else { store.setFrog(task, date: board.today) }
            }
            .help(l.t("task.setFrog"))
            Button(l.t("task.frogMode")) { ui.frogMode = task.uid }
          }
          HStack(spacing: 6) {
            Button(running ? "⏹ " + l.t("task.stopTimer") : "⏱ " + l.t("task.startTimer")) {
                if running { store.stopTimer() } else { store.startTimer(task: task) }
            }
            Button("🍅") { pomo.start(task: task) }.help(l.t("pomo.start"))
            Button("🤖 " + l.t("task.delegate")) { ui.delegateTask = task.uid }
          }
        }
        .controlSize(.small)
    }

    private var subtasks: some View {
        let subs = board.children(of: task)
        return VStack(alignment: .leading, spacing: 6) {
            Text(l.t("task.subtasks")).font(.caption).foregroundStyle(.secondary)
            ForEach(subs) { s in
                HStack {
                    Button { store.setDone(s, s.status != .done) } label: {
                        Image(systemName: s.status == .done ? "checkmark.square.fill" : "square")
                    }
                    .buttonStyle(.plain)
                    Text(s.title).strikethrough(s.status == .done).foregroundStyle(s.status == .done ? .secondary : .primary)
                    Spacer()
                    if let e = s.estimateMin { Text(Fmt.minutes(e)).font(.caption).foregroundStyle(.secondary) }
                    Button { store.deleteTask(s) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                }
            }
            TextField(l.t("task.addSubtask"), text: $newSub)
                .onSubmit {
                    let s = newSub.trimmingCharacters(in: .whitespaces)
                    guard !s.isEmpty else { return }
                    store.newTask(title: s, parentId: task.uid, estimateMin: 25)
                    newSub = ""
                }
        }
    }

    private func setGoal(_ id: String?) {
        task.goalId = id
        if let id, let g = board.goalById[id], task.keyArea.isEmpty { task.keyArea = g.keyArea }
        changed()
    }

    private func changed() { task.updatedAt = Date(); store.save() }

    @ViewBuilder private func field<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            content()
        }
    }
}

/// Date picker with an on/off toggle for optional dates.
struct OptionalDatePicker: View {
    @Binding var date: Date?
    var withTime: Bool
    var body: some View {
        HStack(spacing: 4) {
            if let d = date {
                DatePicker("", selection: Binding(get: { d }, set: { date = $0 }),
                           displayedComponents: withTime ? [.date, .hourAndMinute] : [.date])
                    .labelsHidden()
                Button { date = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless)
            } else {
                Button("—  +") {
                    var c = Day.calendar.dateComponents([.year, .month, .day], from: Date())
                    c.hour = 17
                    date = Day.calendar.date(from: c)
                }
            }
        }
    }
}

/// "HH:mm" text field bound to an optional string; invalid input is ignored.
struct HMField: View {
    @Binding var value: String?
    @State private var text: String
    init(value: Binding<String?>) {
        _value = value
        _text = State(initialValue: value.wrappedValue ?? "")
    }
    var body: some View {
        TextField("", text: $text, prompt: Text("HH:mm"))
            .labelsHidden()
            .frame(width: 64)
            .onAppear { text = value ?? "" }
            .onChange(of: value) { _, v in if v != text { text = v ?? "" } }
            .onSubmit(commit)
            .onChange(of: text) { _, t in if HM.isValid(t) || t.isEmpty { commit() } }
    }
    private func commit() {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { value = nil } else if let m = HM.toMin(t) { value = HM.fromMin(m) }
    }
}
