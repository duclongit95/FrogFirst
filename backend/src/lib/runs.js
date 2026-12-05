// Keeps AgentRun documents in sync with the bridge (background, every 5 s).
import { AgentRun, Task } from '../models/index.js';
import { bridge } from './bridge.js';

export const ACTIVE = ['queued', 'running', 'handoff'];
const FINAL = ['completed', 'failed', 'cancelled'];
const MAX_OUTPUT = 512 * 1024;

const capTail = (s) => (s.length > MAX_OUTPUT ? s.slice(s.length - MAX_OUTPUT) : s);

/** Move the task to review / back to todo when its run ends. */
export async function onRunFinished(run) {
  if (!run.task) return;
  const task = await Task.findById(run.task);
  if (!task || task.status !== 'ai_running') return;
  // another run of the same task may still be active
  if (await AgentRun.exists({ task: task._id, _id: { $ne: run._id }, status: { $in: ACTIVE } })) return;
  task.status = run.status === 'completed' ? 'review' : 'todo';
  await task.save();
}

export async function syncRun(run) {
  if (!ACTIVE.includes(run.status) || !run.bridgeRunId) return run;
  let data;
  try {
    data = await bridge('GET', `/runs/${run.bridgeRunId}?since=${run.outputOffset || 0}`, undefined, { timeoutMs: 5000 });
  } catch (err) {
    if (err.code === 'bridge_offline') return run;
    if (err.status === 404) {
      const age = Date.now() - new Date(run.createdAt).getTime();
      // a run created a moment ago may not be visible yet; a hand-off can still be completed by pasting
      if (age < 15000 || run.status === 'handoff') return run;
      run.status = 'failed';
      run.error = 'The bridge no longer knows this run (it was probably restarted while the run was active).';
      run.endedAt = new Date();
      await run.save();
      await onRunFinished(run);
      return run;
    }
    console.warn('[runs] sync failed', run._id.toString(), err.message);
    return run;
  }
  if (data.output) run.output = capTail((run.output || '') + data.output);
  run.outputOffset = data.offset ?? run.outputOffset;
  if (data.startedAt && !run.startedAt) run.startedAt = data.startedAt;
  const finished = FINAL.includes(data.status) && !FINAL.includes(run.status);
  if (data.status && data.status !== run.status) run.status = data.status;
  if (data.error) run.error = data.error;
  if (data.hint) run.hint = data.hint;
  if (finished) run.endedAt = data.endedAt || new Date();
  await run.save();
  if (finished) await onRunFinished(run);
  return run;
}

let syncing = false;
export async function syncActiveRuns() {
  if (syncing) return;
  syncing = true;
  try {
    const active = await AgentRun.find({ status: { $in: ACTIVE } });
    for (const run of active) await syncRun(run);
  } finally { syncing = false; }
}

let timer = null;
export function startRunSync(ms = 5000) {
  if (timer) return;
  timer = setInterval(() => { syncActiveRuns().catch((err) => console.error('[runs] sync error', err.message)); }, ms);
  timer.unref?.();
}
