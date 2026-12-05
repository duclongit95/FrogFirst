// Pure Pomodoro state machine. No I/O: callers persist the state and act on the returned events.
//
// Phases: idle → work → short_break | long_break → idle
// Every `longEvery` completed work sessions the break is long and the cycle counter resets.
// Events (returned, never thrown) tell the caller what happened and exactly when:
//   { type: 'work_started' | 'work_paused' | 'work_resumed' | 'work_completed' | 'work_cancelled'
//          | 'break_started' | 'break_completed' | 'break_skipped' | 'stopped' | 'interrupted', at, task, ... }

export const IDLE = Object.freeze({
  phase: 'idle', running: false, task: null, startedAt: null, endsAt: null,
  remainingSec: 0, cycle: 0, interruptions: 0, lastEvent: null, lastEventAt: null,
});

const MIN = 60_000;

/** Normalise settings (minutes) with safe defaults. */
export function pomodoroConfig(s = {}) {
  const n = (v, d) => (Number.isFinite(Number(v)) && Number(v) > 0 ? Number(v) : d);
  return {
    work: n(s.pomodoroWork, 25),
    short: n(s.pomodoroShortBreak, 5),
    long: n(s.pomodoroLongBreak, 15),
    longEvery: Math.max(1, Math.round(n(s.pomodoroLongEvery, 4))),
    autoBreak: s.pomodoroAutoBreak !== false,
  };
}

const t = (d) => new Date(d).getTime();
const isBreak = (phase) => phase === 'short_break' || phase === 'long_break';
const withEvent = (state, events) => {
  const last = events[events.length - 1];
  return last ? { ...state, lastEvent: last.type, lastEventAt: new Date(last.at) } : state;
};

export function start(state, { task = null, now = new Date(), settings } = {}) {
  const cfg = pomodoroConfig(settings);
  const at = new Date(now);
  const events = [];
  // starting a new pomodoro while one runs cancels the running one (not counted)
  if (state.phase === 'work') events.push({ type: 'work_cancelled', at, task: state.task, interruptions: state.interruptions });
  const next = {
    ...state, phase: 'work', running: true, task, startedAt: at,
    endsAt: new Date(t(at) + cfg.work * MIN), remainingSec: cfg.work * 60, interruptions: 0,
    cycle: state.phase === 'idle' || isBreak(state.phase) || state.phase === 'work' ? state.cycle : 0,
  };
  events.push({ type: 'work_started', at, task });
  return { state: withEvent(next, events), events };
}

export function pause(state, { now = new Date() } = {}) {
  if (!state.running || state.phase === 'idle') return { state, events: [] };
  const at = new Date(now);
  const remainingSec = Math.max(0, Math.round((t(state.endsAt) - t(at)) / 1000));
  const events = [{ type: state.phase === 'work' ? 'work_paused' : 'break_paused', at, task: state.task, interruptions: state.interruptions }];
  // interruptions are written to the closing time log by the caller, then reset (never double counted)
  const next = { ...state, running: false, endsAt: null, remainingSec, interruptions: state.phase === 'work' ? 0 : state.interruptions };
  return { state: withEvent(next, events), events };
}

export function resume(state, { now = new Date() } = {}) {
  if (state.running || state.phase === 'idle') return { state, events: [] };
  const at = new Date(now);
  const events = [{ type: state.phase === 'work' ? 'work_resumed' : 'break_started', at, task: state.task }];
  const next = { ...state, running: true, startedAt: at, endsAt: new Date(t(at) + state.remainingSec * 1000) };
  return { state: withEvent(next, events), events };
}

/** Skip the current phase. A skipped work session is cancelled and not counted. */
export function skip(state, { now = new Date() } = {}) {
  const at = new Date(now);
  if (state.phase === 'work') {
    const events = [{ type: 'work_cancelled', at, task: state.task, interruptions: state.interruptions, wasRunning: state.running }];
    return { state: withEvent({ ...IDLE, cycle: state.cycle, task: state.task }, events), events };
  }
  if (isBreak(state.phase)) {
    const events = [{ type: 'break_skipped', at, task: state.task }];
    return { state: withEvent({ ...IDLE, cycle: state.cycle, task: state.task }, events), events };
  }
  return { state, events: [] };
}

/** Stop everything and reset the cycle. A running work session is cancelled (not counted). */
export function stop(state, { now = new Date() } = {}) {
  if (state.phase === 'idle') return { state: { ...state, cycle: 0 }, events: [] };
  const at = new Date(now);
  const events = [];
  if (state.phase === 'work') events.push({ type: 'work_cancelled', at, task: state.task, interruptions: state.interruptions, wasRunning: state.running });
  events.push({ type: 'stopped', at, task: state.task });
  return { state: withEvent({ ...IDLE }, events), events };
}

export function interrupt(state, { now = new Date() } = {}) {
  if (state.phase !== 'work') return { state, events: [] };
  const events = [{ type: 'interrupted', at: new Date(now), task: state.task }];
  return { state: withEvent({ ...state, interruptions: state.interruptions + 1 }, events), events };
}

/**
 * Process every phase boundary that has passed by `now` (e.g. after the browser was closed).
 * Each completion is stamped with its exact boundary time, not with `now`.
 */
export function advance(state, { now = new Date(), settings } = {}) {
  const cfg = pomodoroConfig(settings);
  let s = { ...state };
  const events = [];
  for (let guard = 0; guard < 100 && s.running && s.endsAt && t(s.endsAt) <= t(now); guard++) {
    const at = new Date(s.endsAt);
    if (s.phase === 'work') {
      events.push({ type: 'work_completed', at, task: s.task, interruptions: s.interruptions });
      const cycle = s.cycle + 1;
      const isLong = cycle % cfg.longEvery === 0;
      const phase = isLong ? 'long_break' : 'short_break';
      const len = (isLong ? cfg.long : cfg.short) * 60;
      s = { ...s, phase, cycle: isLong ? 0 : cycle, interruptions: 0, remainingSec: len };
      if (cfg.autoBreak) {
        s = { ...s, running: true, startedAt: at, endsAt: new Date(t(at) + len * 1000) };
        events.push({ type: 'break_started', at, task: s.task, long: isLong });
      } else {
        s = { ...s, running: false, startedAt: null, endsAt: null };
      }
    } else if (isBreak(s.phase)) {
      events.push({ type: 'break_completed', at, task: s.task });
      s = { ...IDLE, cycle: s.cycle, task: s.task };
    } else {
      s = { ...s, running: false };
    }
  }
  if (s.running && s.endsAt) s.remainingSec = Math.max(0, Math.round((t(s.endsAt) - t(now)) / 1000));
  return { state: withEvent(s, events), events };
}
