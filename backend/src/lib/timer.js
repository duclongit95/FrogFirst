// Single-handle manual timer: at most one open (end = null) free/focus TimeLog at a time.
import { TimeLog, Task } from '../models/index.js';

const MANUAL_KINDS = ['free', 'focus'];
let beforeStartHook = null;

/** Phase 3 registers a hook here so a manual timer stops the pomodoro. */
export function onBeforeManualStart(fn) { beforeStartHook = fn; }

export async function activeTimer() {
  return TimeLog.findOne({ end: null, kind: { $in: MANUAL_KINDS } }).sort({ start: -1 }).populate('task', 'title abcde frogDate').lean();
}

export async function stopTimer({ taskId = null, note } = {}) {
  const filter = { end: null, kind: { $in: MANUAL_KINDS } };
  if (taskId) filter.task = taskId;
  const open = await TimeLog.find(filter);
  const now = new Date();
  for (const log of open) {
    log.end = now;
    if (note) log.note = note;
    await log.save();
  }
  return open.length;
}

export async function startTimer({ taskId = null, kind = 'free', note = '' } = {}) {
  if (!MANUAL_KINDS.includes(kind)) kind = 'free';
  if (beforeStartHook) await beforeStartHook();
  await stopTimer();
  if (taskId) await Task.updateOne({ _id: taskId, status: 'todo' }, { $set: { status: 'doing' } });
  await TimeLog.create({ task: taskId, start: new Date(), kind, note });
  return activeTimer();
}
