// Claude daily review & plan: create / regenerate / sync / accept, plus the 30 s scheduler.
import mongoose from 'mongoose';
import { AIPlan, Task } from '../models/index.js';
import { loadAnnotated } from '../routes/tasks.js';
import { getSettings } from './settings.js';
import { startClaude, pollClaude, cancelClaude } from './claude.js';
import { bridge } from './bridge.js';
import { buildPlanContext, buildPlanPrompt, extractJson, normalizePlan, planToKeys } from '../logic/aiplan.js';
import { ymd, addDays } from './dates.js';
import { AppError, badRequest } from './errors.js';

const MAX_RAW = 200 * 1024;
const GRACE_MS = 15000;
const STALE_MS = 65 * 60_000;

async function gather(date) {
  const { tasks, goals, settings } = await loadAnnotated();
  const weekAgo = new Date(Date.now() - 7 * 24 * 3600_000);
  const doneRecent = tasks.filter((t) => !t.parent && t.status === 'done' && t.completedAt && new Date(t.completedAt) >= weekAgo)
    .sort((a, b) => new Date(b.completedAt) - new Date(a.completedAt));
  const yesterdayFrog = tasks.find((t) => t.frogDate === addDays(date, -1)) || null;
  return { tasks, goals, settings, doneRecent, yesterdayFrog };
}

export async function createPlan({ date = ymd(), note = '', trigger = 'manual', feedback = '', basedOn = null, agent = 'claude' }) {
  if (await AIPlan.exists({ date, status: 'generating' })) {
    throw new AppError(409, 'plan_running', 'A plan for this day is already being generated');
  }
  const { tasks, goals, settings, doneRecent, yesterdayFrog } = await gather(date);
  const ctx = buildPlanContext({ date, tasks, goals, settings, doneRecent, yesterdayFrog, note });
  const previousPlan = basedOn?.plan ? planToKeys(basedOn.plan, ctx.taskKeyById, ctx.goalKeyById) : null;
  const prompt = buildPlanPrompt({ payload: ctx.payload, language: settings.language, feedback, previousPlan });
  const last = await AIPlan.findOne({ date }).sort({ version: -1 }).lean();

  // id first: the bridge run uses the plan id, so polling can never 404 because of a race
  const id = new mongoose.Types.ObjectId();
  const plan = await AIPlan.create({
    _id: id, date, version: (last?.version || 0) + 1, status: 'generating', trigger, agent, feedback, note: note || basedOn?.note || '',
    basedOn: basedOn?._id || null, bridgeRunId: String(id), prompt,
    keys: { taskById: ctx.taskById, goalById: ctx.goalById, taskKeyById: ctx.taskKeyById, goalKeyById: ctx.goalKeyById },
    startedAt: new Date(),
  });
  try {
    await startClaude(id, prompt, { model: settings.aiPlanModel, agent });
  } catch (err) {
    plan.status = 'failed';
    plan.error = err.message;
    plan.finishedAt = new Date();
    await plan.save();
  }
  return plan;
}

export async function syncPlan(plan) {
  if (plan.status !== 'generating') return plan;
  let run;
  try {
    run = await pollClaude(plan.bridgeRunId);
  } catch (err) {
    const age = Date.now() - new Date(plan.startedAt || plan.createdAt).getTime();
    if (err.status === 404 && age < GRACE_MS) return plan;
    if (err.code === 'bridge_offline' && age < STALE_MS) return plan;
    plan.status = 'failed';
    plan.error = err.status === 404 ? 'The bridge lost this run (it was probably restarted). Try again.' : err.message;
    plan.finishedAt = new Date();
    await plan.save();
    return plan;
  }
  if (!['completed', 'failed', 'cancelled'].includes(run.status)) return plan;
  plan.raw = (run.output || '').slice(-MAX_RAW);
  plan.finishedAt = new Date();
  if (run.status === 'completed') {
    try {
      const json = extractJson(plan.raw);
      const { tasks } = await loadAnnotated();
      const settings = await getSettings();
      plan.plan = normalizePlan(json, {
        ...plan.keys, tasks: new Map(tasks.map((t) => [String(t._id), t])),
        workdayStart: settings.workdayStart, pomodoroWork: settings.pomodoroWork,
      });
      plan.status = 'ready';
      plan.error = '';
    } catch (err) {
      plan.status = 'failed';
      plan.error = `Could not read the AI's answer as a plan: ${err.message}`;
    }
  } else {
    plan.status = run.status === 'cancelled' ? 'cancelled' : 'failed';
    plan.error = run.error || 'AI run failed';
    plan.hint = run.hint || '';
  }
  plan.markModified('plan');
  await plan.save();
  return plan;
}

export async function cancelPlan(plan) {
  if (plan.status === 'generating') {
    await cancelClaude(plan.bridgeRunId);
    plan.status = 'cancelled';
    plan.error = 'Cancelled by user';
    plan.finishedAt = new Date();
    await plan.save();
  }
  return plan;
}

/**
 * Apply an accepted plan: schedule, frog, return unplanned tasks to the backlog, relabel
 * delegate (D/Q3) and eliminate (E/Q4) without running or archiving anything, create ticked new tasks.
 */
export async function acceptPlan(plan, { newTasks: picked = [] } = {}) {
  if (plan.status !== 'ready') throw badRequest(`Only a ready plan can be accepted (status: ${plan.status})`);
  const { date } = plan;
  const p = plan.plan || {};
  const scheduled = new Set((p.schedule || []).map((s) => s.task));
  const existing = new Set((await Task.find({ _id: { $in: [...scheduled] } }, '_id').lean()).map((t) => String(t._id)));
  const ops = [];

  for (const s of p.schedule || []) {
    if (!existing.has(s.task)) continue;
    ops.push({ updateOne: { filter: { _id: s.task }, update: { $set: { plannedDate: date, timeBlock: { start: s.start, end: s.end }, order: s.order, ...(s.abcde ? { abcde: s.abcde } : {}), ...(s.rank ? { abcdeRank: s.rank } : {}) } } } });
  }
  // tasks planned for this day that are not in the plan go back to the backlog
  ops.push({ updateMany: { filter: { plannedDate: date, _id: { $nin: [...existing].map((id) => new mongoose.Types.ObjectId(id)) }, status: { $nin: ['done', 'archived'] } }, update: { $set: { plannedDate: null, timeBlock: null } } } });
  for (const d of p.delegate || []) ops.push({ updateOne: { filter: { _id: d.task }, update: { $set: { abcde: 'D', quadrant: 'Q3' } } } });
  for (const e of p.eliminate || []) ops.push({ updateOne: { filter: { _id: e.task }, update: { $set: { abcde: 'E', quadrant: 'Q4' } } } });
  if (ops.length) await Task.bulkWrite(ops);

  if (p.frog?.task) {
    await Task.updateMany({ frogDate: date, _id: { $ne: p.frog.task } }, { $set: { frogDate: null } });
    await Task.updateOne({ _id: p.frog.task }, { $set: { frogDate: date } });
  }

  const created = [];
  const idx = new Set((picked || []).map(Number));
  for (const [i, n] of (p.newTasks || []).entries()) {
    if (!idx.has(i)) continue;
    created.push(await Task.create({ title: n.title, goal: n.goal || null, abcde: n.abcde, estimateMin: n.estimateMin, description: n.reason || '' }));
  }

  await AIPlan.updateMany({ date, _id: { $ne: plan._id }, status: { $in: ['ready', 'accepted', 'failed', 'cancelled'] } }, { $set: { status: 'superseded' } });
  plan.status = 'accepted';
  plan.acceptedAt = new Date();
  await plan.save();
  return { plan, created: created.length };
}

// ---------------------------------------------------------------- scheduler (30 s)
let busy = false;
async function tick() {
  if (busy) return;
  busy = true;
  try {
    for (const plan of await AIPlan.find({ status: 'generating' })) await syncPlan(plan);
    const s = await getSettings();
    if (!s.aiPlanAuto) return;
    const now = new Date();
    const hm = `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`;
    const date = ymd(now);
    if (hm < (s.aiPlanTime || '07:30')) return;
    if (await AIPlan.exists({ date })) return; // one automatic attempt per day
    try { await bridge('GET', '/health', undefined, { timeoutMs: 3000 }); } catch { return; } // bridge offline – try again later
    console.log(`[ai-plan] auto plan for ${date}`);
    await createPlan({ date, trigger: 'auto' });
  } catch (err) {
    console.error('[ai-plan] tick failed', err.message);
  } finally { busy = false; }
}

let timer = null;
export function startPlanScheduler(ms = 30000) {
  if (timer) return;
  timer = setInterval(tick, ms);
  timer.unref?.();
}
