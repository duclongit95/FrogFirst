import { test } from 'node:test';
import assert from 'node:assert/strict';
import { IDLE, start, pause, resume, skip, stop, interrupt, advance, pomodoroConfig } from '../src/logic/pomodoro.js';

const T0 = new Date('2026-12-05T01:00:00Z');
const at = (min) => new Date(T0.getTime() + min * 60000);
const S = { pomodoroWork: 25, pomodoroShortBreak: 5, pomodoroLongBreak: 15, pomodoroLongEvery: 4, pomodoroAutoBreak: true };

test('config defaults', () => {
  assert.deepEqual(pomodoroConfig({}), { work: 25, short: 5, long: 15, longEvery: 4, autoBreak: true });
  assert.equal(pomodoroConfig({ pomodoroAutoBreak: false }).autoBreak, false);
});

test('work → short break → idle with auto break', () => {
  let { state } = start(IDLE, { task: 't1', now: T0, settings: S });
  assert.equal(state.phase, 'work');
  assert.equal(state.endsAt.getTime(), at(25).getTime());
  let r = advance(state, { now: at(26), settings: S });
  assert.deepEqual(r.events.map((e) => e.type), ['work_completed', 'break_started']);
  assert.equal(r.events[0].at.getTime(), at(25).getTime(), 'completion stamped at the boundary');
  assert.equal(r.state.phase, 'short_break');
  assert.equal(r.state.cycle, 1);
  assert.equal(r.state.endsAt.getTime(), at(30).getTime());
  r = advance(r.state, { now: at(31), settings: S });
  assert.deepEqual(r.events.map((e) => e.type), ['break_completed']);
  assert.equal(r.state.phase, 'idle');
  assert.equal(r.state.cycle, 1, 'cycle kept between pomodoros');
  assert.equal(r.state.lastEvent, 'break_completed');
});

test('advance processes several elapsed boundaries at once (browser closed)', () => {
  const { state } = start(IDLE, { task: 't1', now: T0, settings: S });
  const r = advance(state, { now: at(120), settings: S });
  assert.deepEqual(r.events.map((e) => e.type), ['work_completed', 'break_started', 'break_completed']);
  assert.equal(r.state.phase, 'idle');
});

test('every longEvery-th pomodoro gets a long break and resets the cycle', () => {
  let state = { ...IDLE, cycle: 3 };
  ({ state } = start(state, { task: 't', now: T0, settings: S }));
  const r = advance(state, { now: at(25), settings: S });
  assert.equal(r.state.phase, 'long_break');
  assert.equal(r.state.cycle, 0);
  assert.equal(r.state.endsAt.getTime(), at(40).getTime());
  assert.equal(r.events[1].long, true);
});

test('without auto break the break waits for resume', () => {
  const cfg = { ...S, pomodoroAutoBreak: false };
  const { state } = start(IDLE, { task: 't', now: T0, settings: cfg });
  let r = advance(state, { now: at(30), settings: cfg });
  assert.equal(r.state.phase, 'short_break');
  assert.equal(r.state.running, false);
  assert.equal(r.state.remainingSec, 300);
  r = resume(r.state, { now: at(40) });
  assert.equal(r.state.running, true);
  assert.equal(r.state.endsAt.getTime(), at(45).getTime());
});

test('pause hands interruptions to the caller and resets them; resume keeps remaining time', () => {
  let { state } = start(IDLE, { task: 't', now: T0, settings: S });
  ({ state } = interrupt(state, { now: at(3) }));
  ({ state } = interrupt(state, { now: at(4) }));
  assert.equal(state.interruptions, 2);
  let r = pause(state, { now: at(10) });
  assert.equal(r.events[0].type, 'work_paused');
  assert.equal(r.events[0].interruptions, 2);
  assert.equal(r.state.interruptions, 0, 'reset so the next log does not count them again');
  assert.equal(r.state.remainingSec, 15 * 60);
  r = resume(r.state, { now: at(20) });
  assert.equal(r.state.endsAt.getTime(), at(35).getTime());
  assert.equal(advance(r.state, { now: at(34), settings: S }).events.length, 0);
  assert.equal(advance(r.state, { now: at(35), settings: S }).events[0].type, 'work_completed');
});

test('paused state does not advance', () => {
  let { state } = start(IDLE, { task: 't', now: T0, settings: S });
  ({ state } = pause(state, { now: at(5) }));
  assert.equal(advance(state, { now: at(500), settings: S }).events.length, 0);
});

test('skip cancels work without counting; skip break goes idle', () => {
  let { state } = start(IDLE, { task: 't', now: T0, settings: S });
  let r = skip(state, { now: at(5) });
  assert.equal(r.events[0].type, 'work_cancelled');
  assert.equal(r.state.phase, 'idle');
  assert.equal(r.state.cycle, 0);
  ({ state } = start(IDLE, { task: 't', now: T0, settings: S }));
  ({ state } = advance(state, { now: at(26), settings: S }));
  r = skip(state, { now: at(27) });
  assert.equal(r.events[0].type, 'break_skipped');
  assert.equal(r.state.phase, 'idle');
  assert.equal(r.state.cycle, 1);
});

test('stop resets cycle; interrupt outside work is ignored; restart cancels running work', () => {
  let { state } = start({ ...IDLE, cycle: 2 }, { task: 't', now: T0, settings: S });
  let r = stop(state, { now: at(1) });
  assert.deepEqual(r.events.map((e) => e.type), ['work_cancelled', 'stopped']);
  assert.equal(r.state.cycle, 0);
  assert.equal(interrupt(IDLE).events.length, 0);
  ({ state } = start(IDLE, { task: 'a', now: T0, settings: S }));
  r = start(state, { task: 'b', now: at(2), settings: S });
  assert.deepEqual(r.events.map((e) => e.type), ['work_cancelled', 'work_started']);
  assert.equal(r.state.task, 'b');
});
