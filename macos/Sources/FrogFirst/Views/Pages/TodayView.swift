import SwiftUI
import SwiftData
import FrogCore

struct TodayView: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]
    @Query private var logs: [TimeLogItem]
    @State private var quick: [Abcde: String] = [:]

    var body: some View {
        let board = Board(tasks: tasks, goals: goals, settings: store.settings)
        let today = board.today
        let top = tasks.filter { $0.parentId == nil && $0.status != .archived }
        let planned = top.filter { $0.plannedDate == today || $0.frogDate == today }
        let done = planned.filter { $0.status == .done }.count
        let plannedMin = planned.filter { $0.status.isOpen }.reduce(0) { $0 + ($1.estimateMin ?? 0) }
        let todayLogs = logs.filter { Day.ymd($0.start) == today }
        let worked = Int(todayLogs.reduce(0.0) { $0 + Reports.logMinutes(start: $1.start, end: $1.end) }.rounded())
        let tomatoes = todayLogs.filter { $0.kind == .pomodoro && $0.pomodoroCompleted }.count

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(page: .today)
                AIPlanSlot()
                FrogHero(board: board)
                HStack(spacing: 12) {
                    KPI(label: l.t("today.progress"), value: planned.isEmpty ? "—" : "\(done)/\(planned.count)",
                        sub: planned.isEmpty ? nil : "\(Int((Double(done) / Double(planned.count) * 100).rounded()))%", tint: Theme.frog)
                    KPI(label: l.t("today.plannedMin"), value: Fmt.minutes(plannedMin),
                        sub: plannedMin > store.settings.aiPlanCapacityMin ? "⚠ > \(Fmt.minutes(store.settings.aiPlanCapacityMin))" : nil)
                    KPI(label: l.t("today.worked"), value: Fmt.minutes(worked))
                    KPI(label: l.t("today.tomatoes"), value: "🍅 \(tomatoes)")
                }
                Card {
                    SectionTitle(text: l.t("today.abcdeList"))
                    let open = board.openTop
                    ForEach([Abcde?.some(.A), .some(.B), .some(.C), .some(.D), .some(.E), nil], id: \.self) { letter in
                        let group = open.filter { $0.abcde == letter }
                        if !group.isEmpty || letter == .A || letter == .B {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(letter.map { l.t("abcde.\($0.rawValue)") } ?? l.t("abcde.none"))
                                    .font(.subheadline.bold()).foregroundStyle(Theme.abcde(letter))
                                    .padding(.top, 6)
                                ForEach(group) { TaskRow(task: $0, board: board) }
                                if let letter, letter != .E {
                                    TextField(l.t("task.quickAdd", ["letter": letter.rawValue]), text: Binding(
                                        get: { quick[letter] ?? "" }, set: { quick[letter] = $0 }))
                                        .textFieldStyle(.roundedBorder)
                                        .onSubmit { quickAdd(letter, today) }
                                        .padding(.leading, 8)
                                }
                            }
                        }
                    }
                    let doneToday = top.filter { $0.status == .done && $0.completedAt.map { Day.ymd($0) } == today }
                    if !doneToday.isEmpty {
                        Text(l.t("today.doneToday")).font(.subheadline.bold()).foregroundStyle(.secondary).padding(.top, 8)
                        ForEach(doneToday) { TaskRow(task: $0, board: board, compact: true) }
                    }
                }
                QuoteView()
            }
            .padding(24)
        }
    }

    private func quickAdd(_ letter: Abcde, _ today: String) {
        let text = (quick[letter] ?? "").trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        store.newTask(title: text, abcde: letter, plannedDate: today)
        quick[letter] = ""
    }
}

/// 🐸 Frog of the day hero card.
struct FrogHero: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let board: Board

    var body: some View {
        let frog = board.frog(on: board.today)
        VStack(alignment: .leading, spacing: 10) {
            Text(l.t("today.frogTitle")).font(.headline).foregroundStyle(.white.opacity(0.85))
            if let frog {
                Text(frog.title).font(.title.bold()).foregroundStyle(.white)
                    .strikethrough(frog.status == .done)
                    .onTapGesture { ui.open(frog) }
                if !frog.consequence.isEmpty {
                    Text("⚠ " + frog.consequence).font(.callout).foregroundStyle(.white.opacity(0.8))
                }
                HStack {
                    if frog.status == .done {
                        Text(l.t("today.frogDone")).font(.headline).foregroundStyle(.white)
                    } else {
                        Button { ui.frogMode = frog.uid } label: { Text("🐸 " + l.t("today.eatNow")).bold().padding(.horizontal, 8) }
                            .buttonStyle(.borderedProminent).tint(Theme.orange).controlSize(.large)
                        Button(l.t("task.markDone")) { store.setDone(frog, true) }.controlSize(.large)
                    }
                    Spacer()
                    if let e = frog.estimateMin { Text(Fmt.minutes(e)).foregroundStyle(.white.opacity(0.8)) }
                }
            } else {
                Text(l.t("today.noFrog")).foregroundStyle(.white.opacity(0.85))
                if let s = board.frogSuggestion {
                    HStack {
                        Text("\(l.t("today.suggestion")): ").foregroundStyle(.white.opacity(0.7))
                        AbcdeBadge(abcde: s.abcde, rank: s.abcdeRank)
                        Text(s.title).bold().foregroundStyle(.white)
                        Spacer()
                        Button(l.t("today.chooseFrog")) { store.setFrog(s, date: board.today) }
                            .buttonStyle(.borderedProminent).tint(Theme.orange)
                    }
                } else {
                    Text(l.t("today.noSuggestion")).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Theme.navy, Color(hex: "#24503A")], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 14))
    }
}

/// ✨ AI review card, or the "nothing left" card that leads to 💡 ideas.
struct AIPlanSlot: View {
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    var body: some View {
        if !tasks.isEmpty && !tasks.contains(where: { $0.parentId == nil && $0.status.isOpen }) {
            Card(accent: Theme.orange.opacity(0.6)) {
                Text(l.t("ideas.todayTitle")).font(.headline)
                Text(l.t("ideas.todayText"))
                Button(l.t("ideas.todayBtn")) { ui.page = .ideas }.buttonStyle(.borderedProminent).tint(Theme.orange)
            }
        }
        AIPlanCard()
    }
}
