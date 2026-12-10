import SwiftUI
import SwiftData
import FrogCore

/// 10/90 rule: pick the day (tomorrow after 15:00), move tasks into the plan, choose the frog.
struct PlanningView: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]
    @State private var date: Date = PlanningView.defaultDate()

    static func defaultDate() -> Date {
        let now = Date()
        return HM.minutesOfDay(now) >= 15 * 60 ? Day.calendar.date(byAdding: .day, value: 1, to: now)! : now
    }

    var body: some View {
        let board = Board(tasks: tasks, goals: goals, settings: store.settings)
        let day = Day.ymd(date)
        let open = board.openTop
        let unplanned = open.filter { $0.plannedDate == nil }
        let plan = board.sortAbcde(tasks.filter { $0.parentId == nil && $0.status != .archived && ($0.plannedDate == day || $0.frogDate == day) })
        let total = plan.filter { $0.status.isOpen }.reduce(0) { $0 + ($1.estimateMin ?? 0) }
        let frog = board.frog(on: day)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                PageHeader(page: .planning)
                Spacer()
                DatePicker(l.t("planning.date"), selection: $date, displayedComponents: .date).frame(maxWidth: 240)
            }
            Text("💡 " + l.t("planning.tip")).font(.callout).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 14) {
                column(title: l.t("planning.unplanned") + " (\(unplanned.count))") {
                    ForEach(unplanned) { t in
                        HStack {
                            TaskRow(task: t, board: board, showQuadrant: false, compact: true)
                            Button { t.plannedDate = day; store.touch(t) } label: { Image(systemName: "plus.circle.fill") }
                                .buttonStyle(.borderless).help(l.t("planning.add"))
                        }
                        .draggable(t.uid)
                    }
                    if unplanned.isEmpty { EmptyHint(text: "—") }
                }
                .dropDestination(for: String.self) { ids, _ in
                    for id in ids { if let t = board.byId[id] { t.plannedDate = nil; store.touch(t) } }
                    return true
                }
                column(title: l.t("planning.plan", ["date": Fmt.ymdShort(day)])) {
                    HStack {
                        Text("🐸 " + l.t("planning.frog") + ":").bold()
                        Picker("", selection: Binding(get: { frog?.uid }, set: { id in
                            if let id, let t = board.byId[id] { store.setFrog(t, date: day) } else if let f = frog { store.unsetFrog(f) }
                        })) {
                            Text(l.t("planning.pickFrog")).tag(String?.none)
                            ForEach(plan.filter { $0.status.isOpen }) { Text($0.title).tag(String?.some($0.uid)) }
                        }
                        .labelsHidden()
                    }
                    ForEach(plan) { t in
                        HStack {
                            TaskRow(task: t, board: board, showQuadrant: false, compact: true)
                            Button { t.plannedDate = nil; if t.frogDate == day { t.frogDate = nil }; store.touch(t) } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless).help(l.t("planning.remove"))
                        }
                        .draggable(t.uid)
                    }
                    if plan.isEmpty { EmptyHint(text: l.t("planning.empty")) }
                    Divider()
                    HStack {
                        Text(l.t("planning.total", ["min": Fmt.minutes(total)])).bold()
                        Spacer()
                        if total > 8 * 60 { Text(l.t("planning.over")).foregroundStyle(.red).bold() }
                    }
                }
                .dropDestination(for: String.self) { ids, _ in
                    for id in ids { if let t = board.byId[id] { t.plannedDate = day; store.touch(t) } }
                    return true
                }
            }
        }
        .padding(24)
    }

    private func column<C: View>(title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            ScrollView { VStack(alignment: .leading, spacing: 2) { content() } }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
    }
}
