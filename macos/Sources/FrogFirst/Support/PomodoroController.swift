import Foundation
import AppKit
import Observation
import SwiftData
import UserNotifications
import FrogCore

/// Runs the pure Pomodoro state machine (FrogCore.Pomodoro): persists the state, writes time logs,
/// counts 🍅 on tasks, schedules system notifications and plays the bell.
@MainActor @Observable
final class PomodoroController {
    private(set) var state = PomoState()
    /// Bumped every second while a phase runs so views can re-render the countdown.
    private(set) var tick = 0
    @ObservationIgnored private var logId: String?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let store: AppStore

    private struct Saved: Codable { var state: PomoState; var logId: String? }
    private static var fileURL: URL { AppStore.supportDir.appendingPathComponent("pomodoro.json") }

    init(store: AppStore) {
        self.store = store
        if let data = try? Data(contentsOf: Self.fileURL), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            state = saved.state
            logId = saved.logId
        }
        store.onTaskDone = { [weak self] id in self?.taskDone(id) }
        store.onManualTimerStart = { [weak self] in self?.stop() }
        apply(Pomodoro.advance(state, config: config)) // catch up phases that ended while the app was closed
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.onTick() }
        }
    }

    var config: PomoConfig { store.settings.pomoConfig }
    var isActive: Bool { state.phase != .idle }

    /// Seconds left in the current phase.
    var remaining: Int {
        _ = tick
        if state.running, let e = state.endsAt { return max(0, Int(e.timeIntervalSinceNow.rounded())) }
        return state.phase == .idle ? Int(config.work * 60) : state.remainingSec
    }

    var phaseLength: Int {
        switch state.phase {
        case .work, .idle: return Int(config.work * 60)
        case .short_break: return Int(config.short * 60)
        case .long_break: return Int(config.long * 60)
        }
    }

    /// "🍅 12:34" for the menu bar.
    var menuTitle: String {
        _ = tick
        switch state.phase {
        case .idle: return "🐸"
        case .work: return "🍅 \(Fmt.clock(remaining))" + (state.running ? "" : " ⏸")
        case .short_break, .long_break: return "☕ \(Fmt.clock(remaining))" + (state.running ? "" : " ⏸")
        }
    }

    // MARK: actions

    func start(task: TaskItem?) {
        store.stopTimer() // one timer at a time
        apply(Pomodoro.start(state, task: task?.uid, config: config))
        requestNotificationPermission()
    }
    func pause() { apply(Pomodoro.pause(state)) }
    func resume() { apply(Pomodoro.resume(state)) }
    func skip() { apply(Pomodoro.skip(state)) }
    func stop() { if isActive { apply(Pomodoro.stop(state)) } }
    func interrupt() { apply(Pomodoro.interrupt(state)) }

    private func taskDone(_ id: String) { if state.task == id && isActive { stop() } }

    private func onTick() {
        guard state.running else { return }
        tick &+= 1
        let r = Pomodoro.advance(state, config: config)
        if !r.events.isEmpty { apply(r) }
    }

    // MARK: effects

    private func apply(_ r: PomoResult) {
        state = r.state
        for e in r.events { handle(e) }
        persist()
        scheduleEndNotification()
        tick &+= 1
    }

    private func handle(_ e: PomoEvent) {
        switch e.type {
        case .work_started, .work_resumed:
            let task = e.task.flatMap { store.task($0) }
            let log = TimeLogItem(taskId: e.task, start: e.at)
            log.kind = .pomodoro
            store.context.insert(log)
            logId = log.uid
            if let task, task.status == .todo { task.status = .doing; task.updatedAt = Date() }
            store.save()
        case .work_paused:
            closeLog(at: e.at, completed: false, interruptions: e.interruptions)
        case .work_cancelled:
            closeLog(at: e.at, completed: false, interruptions: e.interruptions)
        case .work_completed:
            closeLog(at: e.at, completed: true, interruptions: e.interruptions)
            if let id = e.task, let t = store.task(id) { t.pomodoros += 1; t.updatedAt = Date(); store.save() }
            bell()
        case .break_completed:
            bell()
        case .break_started, .break_paused, .break_skipped, .stopped, .interrupted:
            break
        }
        store.revision += 1
    }

    private func closeLog(at: Date, completed: Bool, interruptions: Int) {
        guard let id = logId,
              let log = try? store.context.fetch(FetchDescriptor<TimeLogItem>(predicate: #Predicate { $0.uid == id })).first else {
            logId = nil; return
        }
        if log.end == nil { log.end = at }
        log.pomodoroCompleted = completed
        log.interruptions += interruptions
        logId = nil
        store.save()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(Saved(state: state, logId: logId)) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }

    private func bell() {
        guard store.settings.pomodoroSound else { return }
        NSSound(named: "Glass")?.play()
    }

    // MARK: notifications (scheduled ahead so they fire on time even if the app is busy)

    private static let endId = "frogfirst.pomodoro.end"

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func scheduleEndNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.endId])
        guard state.running, let endsAt = state.endsAt, endsAt > Date() else { return }
        let l = L10n(language: store.settings.language)
        let content = UNMutableNotificationContent()
        let taskTitle = state.task.flatMap { store.task($0)?.title } ?? ""
        if state.phase == .work {
            content.title = l.t("pomo.evWorkDone")
            content.body = taskTitle
        } else {
            content.title = l.t("pomo.evBreakDone")
        }
        if store.settings.pomodoroSound { content.sound = .default }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, endsAt.timeIntervalSinceNow), repeats: false)
        center.add(UNNotificationRequest(identifier: Self.endId, content: content, trigger: trigger))
    }
}
