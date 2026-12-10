import SwiftUI
import SwiftData
import FrogCore

struct GoalsView: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query(sort: \GoalItem.createdAt) private var goals: [GoalItem]
    @Query private var tasks: [TaskItem]
    @State private var editing: GoalItem?
    @State private var showDone = false

    var body: some View {
        let board = Board(tasks: tasks, goals: goals, settings: store.settings)
        let shown = goals.filter { showDone || $0.status == "active" }
            .sorted { ($0.status == "active" ? 0 : 1, -$0.priority) < ($1.status == "active" ? 0 : 1, -$1.priority) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom) {
                    PageHeader(page: .goals)
                    Spacer()
                    Toggle(l.t("goals.achieved") + " / " + l.t("goals.dropped"), isOn: $showDone).toggleStyle(.checkbox)
                    Button(l.t("goals.new")) { editing = store.newGoal(title: l.t("goals.title")) }.buttonStyle(.borderedProminent)
                }
                if shown.isEmpty { EmptyHint(text: l.t("goals.empty")) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(shown) { g in GoalCard(goal: g, board: board) { editing = g } }
                }
            }
            .padding(24)
        }
        .sheet(item: $editing) { g in GoalEditor(goal: g) }
    }
}

struct GoalCard: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let goal: GoalItem
    let board: Board
    let onEdit: () -> Void

    var body: some View {
        let mine = board.tasks.filter { $0.goalId == goal.uid && $0.parentId == nil && $0.status != .archived }
        let done = mine.filter { $0.status == .done }.count
        let value = Reports.valueByGoal(board.annotatedList).first { $0.goal == goal.uid }?.value ?? 0
        Card(accent: Color(hex: goal.color).opacity(0.6)) {
            HStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: goal.color)).frame(width: 6, height: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(goal.title).font(.headline).lineLimit(2)
                    HStack(spacing: 6) {
                        Chip(text: l.t("horizon.\(goal.horizon)"))
                        Text(String(repeating: "★", count: goal.priority)).foregroundStyle(Theme.orange).font(.caption)
                        if !goal.keyArea.isEmpty { Chip(text: goal.keyArea, color: .blue) }
                        if goal.status != "active" { Chip(text: l.t("goals.\(goal.status)"), color: .gray) }
                    }
                }
                Spacer()
                Button(action: onEdit) { Image(systemName: "pencil") }.buttonStyle(.borderless)
            }
            if !goal.details.isEmpty { Text(goal.details).font(.callout).foregroundStyle(.secondary).lineLimit(3) }
            ProgressView(value: mine.isEmpty ? 0 : Double(done), total: Double(max(1, mine.count)))
                .tint(Color(hex: goal.color))
            HStack {
                Text(l.t("goals.progress", ["done": done, "total": mine.count])).font(.caption)
                Text("· \(l.t("task.value")) \(String(format: "%.1f", value))").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let d = goal.deadline { Label(Fmt.shortDate(d), systemImage: "flag").font(.caption).foregroundStyle(.secondary) }
            }
            ForEach(board.sortAbcde(mine.filter { $0.status.isOpen }).prefix(4)) { TaskRow(task: $0, board: board, showQuadrant: false, compact: true) }
            Button(l.t("goals.addTask")) { ui.newTask = NewTaskRequest(goalId: goal.uid) }.buttonStyle(.link)
        }
    }
}

struct GoalEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(L10n.self) private var l
    @Environment(\.dismiss) private var dismiss
    @Bindable var goal: GoalItem
    @State private var confirmDelete = false
    private let colors = ["#3FA34D", "#2563EB", "#8B5CF6", "#DC2626", "#F59E0B", "#0EA5E9", "#EC4899", "#6B7280"]

    var body: some View {
        Form {
            TextField(l.t("goals.title"), text: $goal.title)
            TextField(l.t("task.description"), text: $goal.details, axis: .vertical).lineLimit(2...5)
            Picker(l.t("goals.horizon"), selection: $goal.horizon) {
                ForEach(["year", "quarter", "month", "week"], id: \.self) { Text(l.t("horizon.\($0)")).tag($0) }
            }
            Picker(l.t("goals.priority"), selection: $goal.priority) {
                ForEach(1...3, id: \.self) { Text(String(repeating: "★", count: $0)).tag($0) }
            }
            Picker(l.t("task.keyArea"), selection: $goal.keyArea) {
                Text("—").tag("")
                ForEach(Array(Set(store.settings.keyAreas + [goal.keyArea]).filter { !$0.isEmpty }).sorted(), id: \.self) { Text($0).tag($0) }
            }
            LabeledContent(l.t("goals.deadline")) { OptionalDatePicker(date: $goal.deadline, withTime: false) }
            Picker(l.t("goals.status"), selection: $goal.status) {
                ForEach(["active", "achieved", "dropped"], id: \.self) { Text(l.t("goals.\($0)")).tag($0) }
            }
            LabeledContent(l.t("goals.color")) {
                HStack {
                    ForEach(colors, id: \.self) { c in
                        Circle().fill(Color(hex: c)).frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(.primary, lineWidth: goal.color == c ? 2 : 0))
                            .onTapGesture { goal.color = c }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .toolbar {
            ToolbarItem(placement: .destructiveAction) {
                Button(l.t("common.delete"), role: .destructive) { confirmDelete = true }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(l.t("common.save")) { store.save(); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .confirmationDialog(l.t("goals.deleteConfirm", ["title": goal.title]), isPresented: $confirmDelete) {
            Button(l.t("common.delete"), role: .destructive) { dismiss(); store.deleteGoal(goal) }
        }
        .onDisappear { store.save() }
    }
}
