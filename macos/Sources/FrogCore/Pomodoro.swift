import Foundation

// Pure Pomodoro state machine (port of backend/src/logic/pomodoro.js).
// Phases: idle → work → short_break | long_break → idle. Every `longEvery` completed work
// sessions the break is long and the cycle resets. Events tell the caller what happened and when.

public enum PomoPhase: String, Codable, Sendable { case idle, work, short_break, long_break
    public var isBreak: Bool { self == .short_break || self == .long_break }
}

public enum PomoEventType: String, Codable, Sendable {
    case work_started, work_paused, work_resumed, work_completed, work_cancelled
    case break_started, break_paused, break_completed, break_skipped, stopped, interrupted
}

public struct PomoEvent: Equatable, Sendable {
    public var type: PomoEventType
    public var at: Date
    public var task: String?
    public var interruptions: Int = 0
    public var wasRunning: Bool = false
    public var long: Bool = false
}

public struct PomoConfig: Equatable, Sendable {
    public var work: Double, short: Double, long: Double
    public var longEvery: Int
    public var autoBreak: Bool

    public init(work: Double = 25, short: Double = 5, long: Double = 15, longEvery: Int = 4, autoBreak: Bool = true) {
        func pos(_ v: Double, _ d: Double) -> Double { v.isFinite && v > 0 ? v : d }
        self.work = pos(work, 25); self.short = pos(short, 5); self.long = pos(long, 15)
        self.longEvery = Swift.max(1, longEvery); self.autoBreak = autoBreak
    }
}

public struct PomoState: Codable, Equatable, Sendable {
    public var phase: PomoPhase = .idle
    public var running = false
    public var task: String?
    public var startedAt: Date?
    public var endsAt: Date?
    public var remainingSec = 0
    public var cycle = 0
    public var interruptions = 0
    public var lastEvent: String?
    public var lastEventAt: Date?
    public init() {}

    public static let idle = PomoState()
}

public struct PomoResult: Sendable {
    public var state: PomoState
    public var events: [PomoEvent]
}

public enum Pomodoro {
    static func withEvent(_ s: PomoState, _ events: [PomoEvent]) -> PomoState {
        guard let last = events.last else { return s }
        var n = s; n.lastEvent = last.type.rawValue; n.lastEventAt = last.at
        return n
    }

    static func idleKeeping(cycle: Int, task: String?) -> PomoState {
        var s = PomoState(); s.cycle = cycle; s.task = task; return s
    }

    public static func start(_ state: PomoState, task: String?, now: Date = Date(), config: PomoConfig) -> PomoResult {
        var events: [PomoEvent] = []
        if state.phase == .work {
            events.append(PomoEvent(type: .work_cancelled, at: now, task: state.task, interruptions: state.interruptions))
        }
        var n = state
        n.phase = .work; n.running = true; n.task = task; n.startedAt = now
        n.endsAt = now.addingTimeInterval(config.work * 60)
        n.remainingSec = Int((config.work * 60).rounded()); n.interruptions = 0
        events.append(PomoEvent(type: .work_started, at: now, task: task))
        return PomoResult(state: withEvent(n, events), events: events)
    }

    public static func pause(_ state: PomoState, now: Date = Date()) -> PomoResult {
        guard state.running, state.phase != .idle, let endsAt = state.endsAt else { return PomoResult(state: state, events: []) }
        let remaining = Swift.max(0, Int(endsAt.timeIntervalSince(now).rounded()))
        let events = [PomoEvent(type: state.phase == .work ? .work_paused : .break_paused, at: now, task: state.task,
                                interruptions: state.interruptions)]
        var n = state
        n.running = false; n.endsAt = nil; n.remainingSec = remaining
        // interruptions are written to the closing time log by the caller, then reset (never double counted)
        if state.phase == .work { n.interruptions = 0 }
        return PomoResult(state: withEvent(n, events), events: events)
    }

    public static func resume(_ state: PomoState, now: Date = Date()) -> PomoResult {
        guard !state.running, state.phase != .idle else { return PomoResult(state: state, events: []) }
        let events = [PomoEvent(type: state.phase == .work ? .work_resumed : .break_started, at: now, task: state.task)]
        var n = state
        n.running = true; n.startedAt = now; n.endsAt = now.addingTimeInterval(Double(state.remainingSec))
        return PomoResult(state: withEvent(n, events), events: events)
    }

    /// Skip the current phase. A skipped work session is cancelled and not counted.
    public static func skip(_ state: PomoState, now: Date = Date()) -> PomoResult {
        if state.phase == .work {
            let events = [PomoEvent(type: .work_cancelled, at: now, task: state.task, interruptions: state.interruptions,
                                    wasRunning: state.running)]
            return PomoResult(state: withEvent(idleKeeping(cycle: state.cycle, task: state.task), events), events: events)
        }
        if state.phase.isBreak {
            let events = [PomoEvent(type: .break_skipped, at: now, task: state.task)]
            return PomoResult(state: withEvent(idleKeeping(cycle: state.cycle, task: state.task), events), events: events)
        }
        return PomoResult(state: state, events: [])
    }

    /// Stop everything and reset the cycle. Running work is cancelled (not counted).
    public static func stop(_ state: PomoState, now: Date = Date()) -> PomoResult {
        if state.phase == .idle { var n = state; n.cycle = 0; return PomoResult(state: n, events: []) }
        var events: [PomoEvent] = []
        if state.phase == .work {
            events.append(PomoEvent(type: .work_cancelled, at: now, task: state.task, interruptions: state.interruptions,
                                    wasRunning: state.running))
        }
        events.append(PomoEvent(type: .stopped, at: now, task: state.task))
        return PomoResult(state: withEvent(PomoState(), events), events: events)
    }

    public static func interrupt(_ state: PomoState, now: Date = Date()) -> PomoResult {
        guard state.phase == .work else { return PomoResult(state: state, events: []) }
        let events = [PomoEvent(type: .interrupted, at: now, task: state.task)]
        var n = state; n.interruptions += 1
        return PomoResult(state: withEvent(n, events), events: events)
    }

    /// Process every phase boundary that has passed by `now`; completions are stamped at the boundary.
    public static func advance(_ state: PomoState, now: Date = Date(), config: PomoConfig) -> PomoResult {
        var s = state
        var events: [PomoEvent] = []
        var guardCount = 0
        while guardCount < 100, s.running, let endsAt = s.endsAt, endsAt <= now {
            guardCount += 1
            let at = endsAt
            if s.phase == .work {
                events.append(PomoEvent(type: .work_completed, at: at, task: s.task, interruptions: s.interruptions))
                let cycle = s.cycle + 1
                let isLong = cycle % config.longEvery == 0
                let len = Int(((isLong ? config.long : config.short) * 60).rounded())
                s.phase = isLong ? .long_break : .short_break
                s.cycle = isLong ? 0 : cycle
                s.interruptions = 0
                s.remainingSec = len
                if config.autoBreak {
                    s.running = true; s.startedAt = at; s.endsAt = at.addingTimeInterval(Double(len))
                    events.append(PomoEvent(type: .break_started, at: at, task: s.task, long: isLong))
                } else {
                    s.running = false; s.startedAt = nil; s.endsAt = nil
                }
            } else if s.phase.isBreak {
                events.append(PomoEvent(type: .break_completed, at: at, task: s.task))
                s = idleKeeping(cycle: s.cycle, task: s.task)
            } else {
                s.running = false
            }
        }
        if s.running, let endsAt = s.endsAt { s.remainingSec = Swift.max(0, Int(endsAt.timeIntervalSince(now).rounded())) }
        return PomoResult(state: withEvent(s, events), events: events)
    }
}
