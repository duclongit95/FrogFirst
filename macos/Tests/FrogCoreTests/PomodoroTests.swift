import Foundation
import Testing
@testable import FrogCore

private let T0 = Date(timeIntervalSince1970: 1_796_432_400) // fixed instant
private func at(_ min: Double) -> Date { T0.addingTimeInterval(min * 60) }
private let S = PomoConfig(work: 25, short: 5, long: 15, longEvery: 4, autoBreak: true)

@Test func configDefaults() {
    #expect(PomoConfig() == PomoConfig(work: 25, short: 5, long: 15, longEvery: 4, autoBreak: true))
    #expect(PomoConfig(work: 0, short: -1).work == 25)
    #expect(PomoConfig(work: 0, short: -1).short == 5)
}

@Test func workShortBreakIdleWithAutoBreak() {
    let s = Pomodoro.start(.idle, task: "t1", now: T0, config: S).state
    #expect(s.phase == .work)
    #expect(s.endsAt == at(25))
    var r = Pomodoro.advance(s, now: at(26), config: S)
    #expect(r.events.map(\.type) == [.work_completed, .break_started])
    #expect(r.events[0].at == at(25), "completion stamped at the boundary")
    #expect(r.state.phase == .short_break)
    #expect(r.state.cycle == 1)
    #expect(r.state.endsAt == at(30))
    r = Pomodoro.advance(r.state, now: at(31), config: S)
    #expect(r.events.map(\.type) == [.break_completed])
    #expect(r.state.phase == .idle)
    #expect(r.state.cycle == 1, "cycle kept between pomodoros")
    #expect(r.state.lastEvent == "break_completed")
}

@Test func advanceProcessesSeveralBoundaries() {
    let s = Pomodoro.start(.idle, task: "t1", now: T0, config: S).state
    let r = Pomodoro.advance(s, now: at(120), config: S)
    #expect(r.events.map(\.type) == [.work_completed, .break_started, .break_completed])
    #expect(r.state.phase == .idle)
}

@Test func longBreakEveryLongEveryAndCycleReset() {
    var idle = PomoState(); idle.cycle = 3
    let s = Pomodoro.start(idle, task: "t", now: T0, config: S).state
    let r = Pomodoro.advance(s, now: at(25), config: S)
    #expect(r.state.phase == .long_break)
    #expect(r.state.cycle == 0)
    #expect(r.state.endsAt == at(40))
    #expect(r.events[1].long)
}

@Test func withoutAutoBreakBreakWaitsForResume() {
    var cfg = S; cfg.autoBreak = false
    let s = Pomodoro.start(.idle, task: "t", now: T0, config: cfg).state
    var r = Pomodoro.advance(s, now: at(30), config: cfg)
    #expect(r.state.phase == .short_break)
    #expect(!r.state.running)
    #expect(r.state.remainingSec == 300)
    r = Pomodoro.resume(r.state, now: at(40))
    #expect(r.state.running)
    #expect(r.state.endsAt == at(45))
}

@Test func pauseHandsInterruptionsToCallerAndResets() {
    var s = Pomodoro.start(.idle, task: "t", now: T0, config: S).state
    s = Pomodoro.interrupt(s, now: at(3)).state
    s = Pomodoro.interrupt(s, now: at(4)).state
    #expect(s.interruptions == 2)
    var r = Pomodoro.pause(s, now: at(10))
    #expect(r.events[0].type == .work_paused)
    #expect(r.events[0].interruptions == 2)
    #expect(r.state.interruptions == 0)
    #expect(r.state.remainingSec == 15 * 60)
    r = Pomodoro.resume(r.state, now: at(20))
    #expect(r.state.endsAt == at(35))
    #expect(Pomodoro.advance(r.state, now: at(34), config: S).events.isEmpty)
    #expect(Pomodoro.advance(r.state, now: at(35), config: S).events.first?.type == .work_completed)
}

@Test func pausedStateDoesNotAdvance() {
    var s = Pomodoro.start(.idle, task: "t", now: T0, config: S).state
    s = Pomodoro.pause(s, now: at(5)).state
    #expect(Pomodoro.advance(s, now: at(500), config: S).events.isEmpty)
}

@Test func skipCancelsWorkAndSkipsBreak() {
    var s = Pomodoro.start(.idle, task: "t", now: T0, config: S).state
    var r = Pomodoro.skip(s, now: at(5))
    #expect(r.events[0].type == .work_cancelled)
    #expect(r.state.phase == .idle)
    #expect(r.state.cycle == 0)
    s = Pomodoro.start(.idle, task: "t", now: T0, config: S).state
    s = Pomodoro.advance(s, now: at(26), config: S).state
    r = Pomodoro.skip(s, now: at(27))
    #expect(r.events[0].type == .break_skipped)
    #expect(r.state.phase == .idle)
    #expect(r.state.cycle == 1)
}

@Test func stopResetsInterruptIgnoredRestartCancels() {
    var idle = PomoState(); idle.cycle = 2
    var s = Pomodoro.start(idle, task: "t", now: T0, config: S).state
    var r = Pomodoro.stop(s, now: at(1))
    #expect(r.events.map(\.type) == [.work_cancelled, .stopped])
    #expect(r.state.cycle == 0)
    #expect(Pomodoro.interrupt(.idle).events.isEmpty)
    s = Pomodoro.start(.idle, task: "a", now: T0, config: S).state
    r = Pomodoro.start(s, task: "b", now: at(2), config: S)
    #expect(r.events.map(\.type) == [.work_cancelled, .work_started])
    #expect(r.state.task == "b")
}

@Test func stateRoundTripsThroughJSON() throws {
    let s = Pomodoro.start(.idle, task: "t", now: T0, config: S).state
    let data = try JSONEncoder().encode(s)
    #expect(try JSONDecoder().decode(PomoState.self, from: data) == s)
}
