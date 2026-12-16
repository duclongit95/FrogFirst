import SwiftUI
import SwiftData
import FrogCore

struct TasksView: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    @Query(sort: \GoalItem.createdAt) private var goals: [GoalItem]
    @State private var filter = "open"
    @State private var goalFilter: String? = nil
    @State private var projectFilter: String? = nil
    @Query(sort: \ProjectItem.createdAt) private var projects: [ProjectItem]
    @State private var search = ""

    var body: some View {
        let board = Board(tasks: tasks, goals: goals, settings: store.settings)
        let list = board.sortAbcde(tasks.filter { t in
            guard t.parentId == nil else { return false }
            switch filter {
            case "done": guard t.status == .done else { return false }
            case "archived": guard t.status == .archived else { return false }
            default: guard t.status.isOpen else { return false }
            }
            if let g = goalFilter, t.goalId != g { return false }
            if let p = projectFilter, t.projectId != p { return false }
            if !search.isEmpty {
                let q = search.lowercased()
                return t.title.lowercased().contains(q) || t.details.lowercased().contains(q) || t.keyArea.lowercased().contains(q)
            }
            return true
        })
        let shown = filter == "done" ? list.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) } : list
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                PageHeader(page: .tasks)
                Spacer()
                Button(l.t("common.newTask")) { ui.newTask = NewTaskRequest(goalId: goalFilter, projectId: projectFilter) }.buttonStyle(.borderedProminent)
            }
            HStack {
                Picker("", selection: $filter) {
                    Text(l.t("filter.open")).tag("open")
                    Text(l.t("filter.done")).tag("done")
                    Text(l.t("filter.archived")).tag("archived")
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 280)
                Picker("", selection: $goalFilter) {
                    Text(l.t("filter.allGoals")).tag(String?.none)
                    ForEach(goals) { Text($0.title).tag(String?.some($0.uid)) }
                }
                .labelsHidden().frame(maxWidth: 260)
                Picker("", selection: $projectFilter) {
                    Text(l.t("proj.all")).tag(String?.none)
                    ForEach(projects.filter { $0.status != "archived" }) { Text($0.icon + " " + $0.name).tag(String?.some($0.uid)) }
                }
                .labelsHidden().frame(maxWidth: 220)
                TextField(l.t("common.search"), text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                Spacer()
                Text(l.t("filter.count", ["n": shown.count])).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(shown) { TaskRow(task: $0, board: board) }
                    if shown.isEmpty { EmptyHint(text: "—") }
                }
            }
        }
        .padding(24)
    }
}

/// Sheet for "+ Việc mới": title, goal, ABCDE, planned date; opens the drawer after creating.
struct NewTaskSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \GoalItem.createdAt) private var goals: [GoalItem]
    @Query(sort: \ProjectItem.createdAt) private var projects: [ProjectItem]
    let request: NewTaskRequest
    @State private var projectId: String?
    @State private var title = ""
    @State private var goalId: String?
    @State private var abcde: Abcde? = nil
    @State private var estimate: Int? = nil
    @State private var today = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l.t("task.newTitle")).font(.title2.bold())
            TextField(l.t("task.title"), text: $title).textFieldStyle(.roundedBorder).font(.title3)
                .onSubmit(create)
            Picker(l.t("task.goal"), selection: $goalId) {
                Text(l.t("common.noGoal")).tag(String?.none)
                ForEach(goals.filter { $0.status == "active" }) { Text($0.title).tag(String?.some($0.uid)) }
            }
            Picker(l.t("proj.project"), selection: $projectId) {
                Text(l.t("proj.none")).tag(String?.none)
                ForEach(projects.filter { $0.status == "active" || $0.uid == projectId }) { Text($0.icon + " " + $0.name).tag(String?.some($0.uid)) }
            }
            Picker("ABCDE", selection: $abcde) {
                Text(l.t("abcde.none")).tag(Abcde?.none)
                ForEach(Abcde.allCases, id: \.self) { Text(l.t("abcde.\($0.rawValue)")).tag(Abcde?.some($0)) }
            }
            HStack {
                Text(l.t("task.estimate"))
                TextField("", value: $estimate, format: .number).frame(width: 70)
                Spacer()
                Toggle(l.t("common.today"), isOn: $today)
            }
            HStack {
                Spacer()
                Button(l.t("common.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l.t("common.add"), action: create).keyboardShortcut(.defaultAction)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 460)
        .onAppear {
            goalId = request.goalId
            projectId = request.projectId
            today = request.plannedDate == Day.ymd()
        }
    }

    private func create() {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let t = store.newTask(title: title, goalId: goalId, abcde: abcde,
                              plannedDate: today ? Day.ymd() : request.plannedDate, estimateMin: estimate,
                              projectId: projectId)
        dismiss()
        ui.inspected = t.uid
    }
}
