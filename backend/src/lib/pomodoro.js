// Pomodoro service: persists the pure state machine in a singleton document, writes time logs
// exactly at phase boundaries, and keeps running in the background (15 s ticker) even with no browser open.
import { Pomodoro, Task, TimeLog } from '../models/index.js';
import * as sm from '../logic/pomodoro.js';
import { getSettings } from './settings.js';
import { stopTimer, onBeforeManualStart } from './timer.js';
import { onTaskDone } from '../routes/tasks.js';
import { ymd, parseYmd, addDays } from './dates.js';
import { badRequest, notFound } from './errors.js';

// Serialise every state change (HTTP actions and the ticker) so they never interleave.
let chain = Promise.resolve();
function locked(fn) {
  const p = chain.then(fn, fn);
  chain = p.catch(() => {});
  return p;
}

const STATE_KEYS = ['phase', 'running', 'task', 'startedAt', 'endsAt', 'remainingSec', 'cycle', 'interruptions', 'lastEvent', 'lastEventAt'];

async function loadDoc() {
  const doc = await Pomodoro.findOneAndUpdate({ _id: 'singleton' }, { $setOnInsert: { _id: 'singleton' } }, { upsert: true, new: true, setDefaultsOnInsert: true }).lean();
  const state = Object.fromEntries(STATE_KEYS.map((k) => [k, doc[k] ?? sm.IDLE[k]]));
  state.task = doc.task ? String(doc.task) : null;
  return { state, timeLog: doc.timeLog ? String(doc.timeLog) : null };
}

/** Apply events to time logs / tasks. Returns the id of the open pomodoro time log (or null). */
async function applyEvents(events, timeLog) {
  let open = timeLog;
  const close = async (e, extra = {}) => {
    if (!open) return;
    await TimeLog.updateOne({ _id: open, end: null }, { $set: { end: e.at, interruptions: e.interruptions || 0, ...extra } });
    open = null;
  };
  for (const e of events) {
    switch (e.type) {
      case 'work_started':
      case 'work_resumed':
        await close(e);
        open = String((await TimeLog.create({ task: e.task || null, start: e.at, kind: 'pomodoro' }))._id);
        break;
      case 'work_paused':
      case 'work_cancelled':
        await close(e);
        break;
      case 'work_completed':
        await close(e, { pomodoroCompleted: true });
        if (e.task) await Task.updateOne({ _id: e.task }, { $inc: { pomodoros: 1 } });
        break;
      default:
        break;
    }
  }
  return open;
}

async function commit(result, timeLog) {
  const open = await applyEvents(result.events, timeLog);
  const set = Object.fromEntries(STATE_KEYS.map((k) => [k, result.state[k] ?? null]));
  set.timeLog = open;
  await Pomodoro.updateOne({ _id: 'singleton' }, { $set: set });
  return { ...result.state, timeLog: open };
}

/** Advance to `now` (closing anything that elapsed) and return the fresh state. */
export function tick(now = new Date()) {
  return locked(async () => {
    const [{ state, timeLog }, settings] = await Promise.all([loadDoc(), getSettings()]);
    const r = sm.advance(state, { now, settings });
    if (!r.events.length && r.state.remainingSec === state.remainingSec) return { ...state, timeLog };
    return commit(r, timeLog);
  });
}

const ACTIONS = ['start', 'pause', 'resume', 'skip', 'stop', 'interrupt'];

export function act(action, { task = null, now = new Date() } = {}) {
  if (!ACTIONS.includes(action)) return Promise.reject(badRequest(`Unknown pomodoro action: ${action}`));
  return locked(async () => {
    const [{ state: raw, timeLog }, settings] = await Promise.all([loadDoc(), getSettings()]);
    // settle anything that already elapsed before applying the action
    const pre = sm.advance(raw, { now, settings });
    const openAfterPre = await applyEvents(pre.events, timeLog);
    let state = pre.state;
    if (action === 'start') {
      if (task && !(await Task.exists({ _id: task }))) throw notFound('Task');
      await stopTimer(); // single handle: a pomodoro stops the manual timer
      if (task) await Task.updateOne({ _id: task, status: 'todo' }, { $set: { status: 'doing' } });
      return commit(sm.start(state, { task: task || state.task, now, settings }), openAfterPre);
    }
    state = { ...state };
    return commit(sm[action](state, { now, settings }), openAfterPre);
  });
}

/** Stop the pomodoro (used when a manual timer starts or the pomodoro's task is completed). */
export const stopPomodoro = () => act('stop');

onBeforeManualStart(async () => {
  const { state } = await loadDoc();
  if (state.phase !== 'idle') await stopPomodoro();
});
onTaskDone(async (task) => {
  const { state } = await loadDoc();
  if (state.phase !== 'idle' && state.task === String(task._id)) await stopPomodoro();
});

export async function todayStats(date = ymd()) {
  const logs = await TimeLog.find({ kind: 'pomodoro', start: { $gte: parseYmd(date), $lt: parseYmd(addDays(date, 1)) } }).lean();
  const now = Date.now();
  const minutes = logs.reduce((s, l) => s + Math.max(0, ((l.end ? new Date(l.end).getTime() : now) - new Date(l.start).getTime()) / 60000), 0);
  return {
    date,
    pomodoros: logs.filter((l) => l.pomodoroCompleted).length,
    focusMinutes: Math.round(minutes),
    interruptions: logs.reduce((s, l) => s + (l.interruptions || 0), 0),
  };
}

let ticker = null;
export function startTicker(ms = 15000) {
  if (ticker) return;
  ticker = setInterval(() => { tick().catch((err) => console.error('[pomodoro] tick failed', err.message)); }, ms);
  ticker.unref?.();
}
