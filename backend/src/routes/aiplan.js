import { Router } from 'express';
import mongoose from 'mongoose';
import { AIPlan, Goal, Task } from '../models/index.js';
import { ah, notFound, badRequest, AppError } from '../lib/errors.js';
import { createPlan, syncPlan, cancelPlan, acceptPlan } from '../lib/aiplan.js';
import { startClaude, pollClaude, runClaudeAndWait, checkAgent } from '../lib/claude.js';
import { getSettings } from '../lib/settings.js';
import { buildAssistPrompt, extractJson, normalizeAssist } from '../logic/aiplan.js';
import { ymd, isYmd } from '../lib/dates.js';

const r = Router();
const PUBLIC = '-prompt -keys';

async function loadPlan(id) {
  const plan = await AIPlan.findById(id);
  if (!plan) throw notFound('Plan');
  return plan;
}

// latest version for a day + the version list
r.get('/ai-plan', ah(async (req, res) => {
  const date = isYmd(req.query.date) ? req.query.date : ymd();
  const versions = await AIPlan.find({ date }, 'version status trigger createdAt acceptedAt').sort({ version: -1 }).lean();
  let current = null;
  // a running request first; otherwise the newest version that is not superseded (a fresh alternative must show up after "make another plan")
  const pick = versions.find((v) => v.status === 'generating') || versions.find((v) => v.status !== 'superseded') || versions[0];
  if (pick) {
    const doc = await syncPlan(await loadPlan(pick._id));
    current = await AIPlan.findById(doc._id, PUBLIC).lean();
  }
  res.json({ date, plan: current, versions });
}));

r.get('/ai-plan/:id', ah(async (req, res) => {
  const plan = await syncPlan(await loadPlan(req.params.id));
  res.json(await AIPlan.findById(plan._id, PUBLIC).lean());
}));

r.post('/ai-plan', ah(async (req, res) => {
  const date = isYmd(req.body?.date) ? req.body.date : ymd();
  const plan = await createPlan({ date, note: String(req.body?.note || ''), trigger: 'manual', agent: checkAgent(req.body?.agent) });
  res.status(201).json(await AIPlan.findById(plan._id, PUBLIC).lean());
}));

r.post('/ai-plan/:id/regenerate', ah(async (req, res) => {
  const base = await loadPlan(req.params.id);
  const plan = await createPlan({ date: base.date, trigger: 'regenerate', feedback: String(req.body?.feedback || ''), basedOn: base.plan ? base : null, note: base.note, agent: checkAgent(req.body?.agent || base.agent) });
  res.status(201).json(await AIPlan.findById(plan._id, PUBLIC).lean());
}));

r.post('/ai-plan/:id/cancel', ah(async (req, res) => {
  const plan = await cancelPlan(await loadPlan(req.params.id));
  res.json(await AIPlan.findById(plan._id, PUBLIC).lean());
}));

r.post('/ai-plan/:id/accept', ah(async (req, res) => {
  const { plan, created } = await acceptPlan(await loadPlan(req.params.id), { newTasks: req.body?.newTasks || [] });
  res.json({ plan: await AIPlan.findById(plan._id, PUBLIC).lean(), created });
}));

// raw output of a failed plan ("Xem output của Claude")
r.get('/ai-plan/:id/raw', ah(async (req, res) => {
  const plan = await AIPlan.findById(req.params.id, 'raw prompt error hint').lean();
  if (!plan) throw notFound('Plan');
  res.json(plan);
}));

// 🩺 check the exact Claude path used by the planner
r.post('/ai-plan/test', ah(async (req, res) => {
  const agent = checkAgent(req.body?.agent);
  const t0 = Date.now();
  try {
    const run = await runClaudeAndWait(new mongoose.Types.ObjectId(), 'Reply with exactly the word OK', { timeoutMs: 120000, agent });
    const output = (run.output || '').trim();
    const ok = run.status === 'completed' && /\bOK\b/i.test(output);
    res.json({ ok, agent, output: output.slice(-2000), error: ok ? '' : [run.error || (run.status === 'completed' ? `Unexpected answer: ${output.slice(0, 200)}` : run.status), run.hint].filter(Boolean).join('\n\n'), ms: Date.now() - t0 });
  } catch (err) {
    res.json({ ok: false, agent, output: '', error: err.message, code: err.code, ms: Date.now() - t0 });
  }
}));

// ---------------------------------------------------------------- ✨ assist for one task
const assists = new Map(); // runId -> { taskId, startedAt }
setInterval(() => { const cut = Date.now() - 3600_000; for (const [k, v] of assists) if (v.startedAt < cut) assists.delete(k); }, 600_000).unref();

r.post('/tasks/:id/ai-assist', ah(async (req, res) => {
  const task = await Task.findById(req.params.id).lean();
  if (!task) throw notFound('Task');
  const [goal, steps, settings] = await Promise.all([
    task.goal ? Goal.findById(task.goal).lean() : null, Task.find({ parent: task._id }).lean(), getSettings(),
  ]);
  const agent = checkAgent(req.body?.agent);
  const runId = String(new mongoose.Types.ObjectId());
  assists.set(runId, { taskId: String(task._id), startedAt: Date.now(), agent });
  try {
    await startClaude(runId, buildAssistPrompt({ task, goal, steps, settings, language: settings.language }), { model: settings.aiPlanModel, agent });
  } catch (err) { assists.delete(runId); throw err; }
  res.status(201).json({ runId, agent });
}));

r.get('/ai-assist/:runId', ah(async (req, res) => {
  const meta = assists.get(req.params.runId);
  if (!meta) throw new AppError(404, 'assist_not_found', 'This suggestion is no longer available – ask again');
  let run;
  try { run = await pollClaude(req.params.runId); } catch (err) {
    if (err.status === 404 && Date.now() - meta.startedAt < 15000) return res.json({ status: 'running', elapsedMs: Date.now() - meta.startedAt });
    throw err;
  }
  if (['queued', 'running'].includes(run.status)) return res.json({ status: 'running', elapsedMs: Date.now() - meta.startedAt });
  if (run.status !== 'completed') return res.json({ status: 'failed', error: run.error, hint: run.hint, output: run.output });
  try {
    const suggestion = normalizeAssist(extractJson(run.output));
    const task = await Task.findById(meta.taskId).lean();
    if (!task) throw badRequest('The task no longer exists');
    return res.json({
      status: 'ready', agent: meta.agent, suggestion, elapsedMs: Date.now() - meta.startedAt,
      current: { abcde: task.abcde, impact: task.impact, effort: task.effort, estimateMin: task.estimateMin, consequence: task.consequence },
    });
  } catch (err) {
    return res.json({ status: 'failed', error: `Could not read the AI's answer: ${err.message}`, output: run.output });
  }
}));

export default r;
