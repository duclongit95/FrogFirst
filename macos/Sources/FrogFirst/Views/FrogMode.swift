import SwiftUI
import SwiftData
import FrogCore

/// Full-window single-task focus: deep focus countdown ring, sub-task checklist, Done / Pause / Exit (Esc).
struct FrogModeView: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]
    let taskId: String
    @State private var endsAt: Date?
    @State private var remaining: Int = 0
    @State private var started = false
    @State private var usePomodoro = false
    @Environment(PomodoroController.self) private var pomo

    var body: some View {
        let board = Board(tasks: tasks, goals: goals, settings: store.settings)
        let focusSec = store.settings.focusMinutes * 60
        ZStack {
            LinearGradient(colors: [Color(hex: "#0F172A"), Color(hex: "#14352A")], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            if let task = board.byId[taskId] {
                VStack(spacing: 22) {
                    Text(l.t("frog.single")).foregroundStyle(.white.opacity(0.6))
                    HStack { Text("🐸").font(.system(size: 40)); Text(task.title).font(.largeTitle.bold()).foregroundStyle(.white) }
                        .multilineTextAlignment(.center)
                    Picker("", selection: $usePomodoro) {
                        Text(l.t("frog.deep", ["min": store.settings.focusMinutes])).tag(false)
                        Text("🍅 " + l.t("frog.pomodoro")).tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 320)
                    .disabled(endsAt != nil || (pomo.isActive && pomo.state.task == taskId))
                    if usePomodoro {
                        PomodoroRing(size: 260, onDark: true)
                        HStack(spacing: 12) {
                            PomodoroControls(taskId: taskId)
                            Button("✓ " + l.t("frog.done")) { store.setDone(task, true); exit() }
                                .buttonStyle(.borderedProminent).tint(Theme.frog).controlSize(.large)
                            Button(l.t("frog.exit")) { exit() }.keyboardShortcut(.cancelAction).controlSize(.large)
                        }
                    } else {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        let left = endsAt.map { max(0, Int($0.timeIntervalSince(ctx.date).rounded())) } ?? (started ? remaining : focusSec)
                        ZStack {
                            Circle().stroke(.white.opacity(0.12), lineWidth: 14)
                            Circle().trim(from: 0, to: CGFloat(left) / CGFloat(max(1, focusSec)))
                                .stroke(Theme.orange, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            VStack {
                                Text(Fmt.clock(left)).font(.system(size: 52, weight: .bold, design: .rounded)).monospacedDigit()
                                    .foregroundStyle(.white)
                                Text(l.t("frog.deep", ["min": store.settings.focusMinutes])).foregroundStyle(.white.opacity(0.6))
                                if left == 0 && started { Text(l.t("frog.finished")).foregroundStyle(Theme.orange) }
                            }
                        }
                        .frame(width: 260, height: 260)
                    }
                    HStack(spacing: 12) {
                        if endsAt == nil {
                            Button(started ? l.t("frog.resume") : l.t("frog.start")) { start(focusSec) }
                                .buttonStyle(.borderedProminent).tint(Theme.orange)
                        } else {
                            Button(l.t("frog.pause")) { pause() }
                        }
                        Button("✓ " + l.t("frog.done")) { store.setDone(task, true); exit() }
                            .buttonStyle(.borderedProminent).tint(Theme.frog)
                        Button(l.t("frog.exit")) { exit() }.keyboardShortcut(.cancelAction)
                    }
                    .controlSize(.large)
                    }
                    let subs = board.children(of: task)
                    if !subs.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(l.t("frog.steps")).foregroundStyle(.white.opacity(0.6))
                            ForEach(subs) { s in
                                Button { store.setDone(s, s.status != .done) } label: {
                                    HStack {
                                        Image(systemName: s.status == .done ? "checkmark.square.fill" : "square")
                                        Text(s.title).strikethrough(s.status == .done)
                                    }
                                    .foregroundStyle(.white.opacity(s.status == .done ? 0.5 : 0.95))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: 520, alignment: .leading)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(40)
            }
        }
        .onAppear { usePomodoro = pomo.isActive && pomo.state.task == taskId }
        .onDisappear { if endsAt != nil { store.stopTimer(for: taskId) } }
    }

    private func start(_ focusSec: Int) {
        let secs = started ? remaining : focusSec
        endsAt = Date().addingTimeInterval(Double(secs))
        started = true
        if store.runningLog?.taskId != taskId, let t = store.task(taskId) { store.startTimer(task: t, kind: .focus) }
    }

    private func pause() {
        if let e = endsAt { remaining = max(0, Int(e.timeIntervalSinceNow.rounded())) }
        endsAt = nil
        store.stopTimer(for: taskId)
    }

    private func exit() {
        if endsAt != nil { store.stopTimer(for: taskId) }
        endsAt = nil
        ui.frogMode = nil
    }
}

/// Floating bar at the bottom while a manual timer runs.
struct TimerBar: View {
    @Environment(AppStore.self) private var store
    @Environment(PomodoroController.self) private var pomo
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query(filter: #Predicate<TimeLogItem> { $0.end == nil }) private var running: [TimeLogItem]
    @Query private var tasks: [TaskItem]

    var body: some View {
        if pomo.isActive {
            HStack(spacing: 12) {
                Text(pomo.state.phase == .work ? "🍅" : "☕")
                Text(l.t("pomo.phase.\(pomo.state.phase.rawValue)")).foregroundStyle(.secondary)
                if let id = pomo.state.task, let t = tasks.first(where: { $0.uid == id }) {
                    Text(t.title).bold().lineLimit(1).onTapGesture { ui.open(t) }
                }
                Spacer()
                Text(Fmt.clock(pomo.remaining) + (pomo.state.running ? "" : " ⏸")).monospacedDigit().font(.title3.bold())
                PomodoroControls(taskId: pomo.state.task).controlSize(.small)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(.regularMaterial)
            .overlay(alignment: .top) { Divider() }
        } else if let log = running.first(where: { $0.kind != .pomodoro }) {
            let task = log.taskId.flatMap { id in tasks.first { $0.uid == id } }
            HStack(spacing: 12) {
                Image(systemName: "stopwatch").foregroundStyle(Theme.orange)
                Text(l.t("timer.running")).foregroundStyle(.secondary)
                Text(task?.title ?? l.t("timer.noTask")).bold().lineLimit(1)
                    .onTapGesture { if let task { ui.open(task) } }
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(Fmt.clock(Int(ctx.date.timeIntervalSince(log.start)))).monospacedDigit().font(.title3.bold())
                }
                Button("⏹ " + l.t("timer.stop")) { store.stopTimer() }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial)
            .overlay(alignment: .top) { Divider() }
        }
    }
}
