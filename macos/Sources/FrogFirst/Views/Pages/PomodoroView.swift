import SwiftUI
import SwiftData
import FrogCore

struct PomodoroView: View {
    @Environment(AppStore.self) private var store
    @Environment(PomodoroController.self) private var pomo
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]
    @Query private var logs: [TimeLogItem]
    @State private var selected: String?

    var body: some View {
        let board = Board(tasks: tasks, goals: goals, settings: store.settings)
        let today = board.today
        let todayLogs = logs.filter { $0.kind == .pomodoro && Day.ymd($0.start) == today }
        let count = todayLogs.filter(\.pomodoroCompleted).count
        let focus = Int(todayLogs.reduce(0.0) { $0 + Reports.logMinutes(start: $1.start, end: $1.end) }.rounded())
        let interruptions = todayLogs.reduce(0) { $0 + $1.interruptions } + pomo.state.interruptions
        let s = store.settings
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(page: .pomodoro)
                HStack(alignment: .top, spacing: 18) {
                    Card {
                        Picker(l.t("pomo.task"), selection: Binding(get: { selected ?? pomo.state.task ?? board.frog(on: today)?.uid },
                                                                     set: { selected = $0 })) {
                            Text(l.t("pomo.noTask")).tag(String?.none)
                            ForEach(board.openTop) { t in Text((t.frogDate == today ? "🐸 " : "") + t.title).tag(String?.some(t.uid)) }
                        }
                        .disabled(pomo.isActive)
                        PomodoroRing(size: 260)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                        PomodoroControls(taskId: selected ?? board.frog(on: today)?.uid)
                            .frame(maxWidth: .infinity)
                        Text(l.t("pomo.configLine", ["work": s.pomodoroWork, "short": s.pomodoroShortBreak,
                                                     "long": s.pomodoroLongBreak, "every": s.pomodoroLongEvery]))
                            .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: 520)
                    VStack(spacing: 12) {
                        KPI(label: l.t("pomo.todayCount"), value: "🍅 \(count)", tint: .red)
                        KPI(label: l.t("pomo.focusMin"), value: Fmt.minutes(focus))
                        KPI(label: l.t("pomo.interruptions"), value: "⚡ \(interruptions)")
                        KPI(label: l.t("pomo.cycle"), value: "\(pomo.state.cycle)/\(s.pomodoroLongEvery)")
                    }
                    .frame(maxWidth: 240)
                }
                Card {
                    SectionTitle(text: l.t("pomo.guideTitle"))
                    ForEach(Array(l.list("pomo.guide").enumerated()), id: \.offset) { i, line in
                        Text("\(i + 1). \(line)").font(.callout)
                    }
                }
            }
            .padding(24)
        }
    }
}

/// Countdown ring for the current Pomodoro phase.
struct PomodoroRing: View {
    @Environment(PomodoroController.self) private var pomo
    @Environment(L10n.self) private var l
    @Environment(AppStore.self) private var store
    var size: CGFloat = 220
    var onDark = false

    var body: some View {
        let left = pomo.remaining
        let total = max(1, pomo.phaseLength)
        let color: Color = pomo.state.phase.isBreak ? Theme.frog : .red
        ZStack {
            Circle().stroke((onDark ? Color.white : Color.primary).opacity(0.1), lineWidth: 14)
            Circle().trim(from: 0, to: CGFloat(left) / CGFloat(total))
                .stroke(color, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.3), value: left)
            VStack(spacing: 4) {
                Text(l.t("pomo.phase.\(pomo.state.phase.rawValue)") + (pomo.isActive && !pomo.state.running ? " · " + l.t("pomo.paused") : ""))
                    .foregroundStyle(onDark ? .white.opacity(0.7) : .secondary)
                Text(Fmt.clock(left)).font(.system(size: size / 5, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(onDark ? .white : .primary)
                if let id = pomo.state.task, let t = store.task(id) {
                    Text(t.title).font(.caption).lineLimit(1).foregroundStyle(onDark ? .white.opacity(0.6) : .secondary)
                        .frame(maxWidth: size * 0.7)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

struct PomodoroControls: View {
    @Environment(AppStore.self) private var store
    @Environment(PomodoroController.self) private var pomo
    @Environment(L10n.self) private var l
    let taskId: String?

    var body: some View {
        HStack(spacing: 8) {
            switch pomo.state.phase {
            case .idle:
                Button("🍅 " + l.t("pomo.start")) { pomo.start(task: taskId.flatMap { store.task($0) }) }
                    .buttonStyle(.borderedProminent).tint(.red)
            case .work:
                if pomo.state.running {
                    Button(l.t("pomo.pause")) { pomo.pause() }
                    Button("⚡ " + l.t("pomo.interrupt")) { pomo.interrupt() }.help(l.t("pomo.interruptHint"))
                } else {
                    Button(l.t("pomo.resume")) { pomo.resume() }.buttonStyle(.borderedProminent).tint(.red)
                }
                Button(l.t("pomo.skip")) { pomo.skip() }.help(l.t("pomo.skipHint"))
                Button(l.t("pomo.stop")) { pomo.stop() }
            case .short_break, .long_break:
                if pomo.state.running {
                    Button(l.t("pomo.pause")) { pomo.pause() }
                } else {
                    Button(l.t("pomo.startBreak")) { pomo.resume() }.buttonStyle(.borderedProminent).tint(Theme.frog)
                }
                Button(l.t("pomo.skip")) { pomo.skip() }
                Button(l.t("pomo.stop")) { pomo.stop() }
            }
        }
        .controlSize(.large)
    }
}

/// Menu bar extra: countdown in the title, controls in the menu.
struct MenuBarContent: View {
    @Environment(AppStore.self) private var store
    @Environment(PomodoroController.self) private var pomo
    @Environment(L10n.self) private var l
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let phase = l.t("pomo.phase.\(pomo.state.phase.rawValue)")
        Text(pomo.isActive ? "\(phase) · \(Fmt.clock(pomo.remaining))" : phase)
        if let id = pomo.state.task, let t = store.task(id) { Text(t.title) }
        Divider()
        switch pomo.state.phase {
        case .idle:
            Button(l.t("menu.startFrog")) {
                let frog = store.all(TaskItem.self).first { $0.frogDate == Day.ymd() && $0.status.isOpen && $0.parentId == nil }
                pomo.start(task: frog)
            }
        case .work:
            if pomo.state.running {
                Button(l.t("pomo.pause")) { pomo.pause() }
                Button("⚡ " + l.t("pomo.interrupt")) { pomo.interrupt() }
            } else {
                Button(l.t("pomo.resume")) { pomo.resume() }
            }
            Button(l.t("pomo.skip")) { pomo.skip() }
            Button(l.t("pomo.stop")) { pomo.stop() }
        case .short_break, .long_break:
            Button(pomo.state.running ? l.t("pomo.pause") : l.t("pomo.startBreak")) {
                if pomo.state.running { pomo.pause() } else { pomo.resume() }
            }
            Button(l.t("pomo.skip")) { pomo.skip() }
            Button(l.t("pomo.stop")) { pomo.stop() }
        }
        Divider()
        Button(l.t("capture.menu")) {
            openWindow(id: "capture")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button(l.t("menu.open")) {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button(l.t("menu.quit")) { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
