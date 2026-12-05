import { Router } from 'express';
import mongoose from 'mongoose';
import { AgentRun, Goal, Settings, Task } from '../models/index.js';
import { ah, badRequest, notFound } from '../lib/errors.js';
import { bridge, bridgeUrl } from '../lib/bridge.js';
import { getSettings } from '../lib/settings.js';
import { ACTIVE, onRunFinished, syncRun } from '../lib/runs.js';
import { buildDelegatePrompt } from '../logic/prompt.js';

const r = Router();

// ---------------------------------------------------------------- bridge status / agents / roots
r.get('/ai/status', ah(async (_req, res) => {
  try {
    const h = await bridge('GET', '/health', undefined, { timeoutMs: 3000 });
    res.json({ online: true, url: bridgeUrl(), ...h });
  } catch (err) {
    res.json({ online: false, url: bridgeUrl(), error: err.message, code: err.code });
  }
}));

r.get('/ai/agents', ah(async (req, res) => {
  res.json(await bridge('GET', `/agents${req.query.rescan ? '?rescan=1' : ''}`, undefined, { timeoutMs: 60000 }));
}));

r.get('/ai/agents/:id/help', ah(async (req, res) => res.json(await bridge('GET', `/agents/${encodeURIComponent(req.params.id)}/help`))));

r.get('/ai/roots', ah(async (_req, res) => res.json(await bridge('GET', '/roots'))));
r.post('/ai/roots', ah(async (req, res) => res.status(201).json(await bridge('POST', '/roots', { path: req.body?.path }))));
r.delete('/ai/roots', ah(async (req, res) => res.json(await bridge('DELETE', '/roots', { path: req.body?.path || req.query.path }))));
r.post('/ai/pick-folder', ah(async (_req, res) => res.json(await bridge('POST', '/pick-folder', {}, { timeoutMs: 6 * 60_000 }))));

// ---------------------------------------------------------------- delegate a task
async function rememberWorkdir(workdir) {
  if (!workdir) return;
  const s = await getSettings();
  const recent = [workdir, ...(s.recentWorkdirs || []).filter((w) => w !== workdir)].slice(0, 8);
  await Settings.updateOne({ _id: 'singleton' }, { $set: { recentWorkdirs: recent } });
}

r.post('/tasks/:id/delegate', ah(async (req, res) => {
  const { agentId, workdir = '', allowWrite = false, note = '', model = '' } = req.body || {};
  if (!agentId) throw badRequest('agentId is required');
  const task = await Task.findById(req.params.id);
  if (!task) throw notFound('Task');
  const [goal, steps, settings] = await Promise.all([
    task.goal ? Goal.findById(task.goal).lean() : null,
    Task.find({ parent: task._id }).sort({ order: 1, createdAt: 1 }).lean(),
    getSettings(),
  ]);
  const prompt = buildDelegatePrompt({ task, goal, steps, note, language: settings.language, allowWrite, workdir });

  // Create the id first so polling can never race the bridge; nothing is saved if the bridge refuses
  // (folder / configuration errors are not failed runs).
  const id = new mongoose.Types.ObjectId();
  const started = await bridge('POST', '/runs', {
    id: String(id), agentId, prompt, workdir, allowWrite: !!allowWrite, model: model || '', title: task.title,
  });

  const run = await AgentRun.create({
    _id: id, task: task._id, agentId, agentName: started.agentName || agentId, mode: started.mode || 'auto',
    allowWrite: !!started.allowWrite, workdir: started.workdir || workdir, prompt, bridgeRunId: String(id),
    status: started.status || 'queued', output: started.output || '', outputOffset: started.offset || 0,
    error: started.error || '', hint: started.hint || '', startedAt: new Date(),
  });
  if (['completed', 'failed', 'cancelled'].includes(run.status)) run.endedAt = new Date();

  task.status = 'ai_running';
  task.abcde = 'D';
  task.quadrant = 'Q3';
  if (workdir) task.workdir = workdir;
  await task.save();
  await rememberWorkdir(workdir);
  if (run.endedAt) { await run.save(); await onRunFinished(run); }
  res.status(201).json(run);
}));

// ---------------------------------------------------------------- runs
r.get('/runs', ah(async (req, res) => {
  const filter = {};
  if (req.query.task) filter.task = req.query.task;
  const limit = Math.min(200, Number(req.query.limit) || 30);
  const runs = await AgentRun.find(filter, '-prompt -output').sort({ createdAt: -1 }).limit(limit).populate('task', 'title status').lean();
  res.json(runs);
}));

r.get('/runs/:id', ah(async (req, res) => {
  let run = await AgentRun.findById(req.params.id);
  if (!run) throw notFound('Run');
  if (ACTIVE.includes(run.status)) run = await syncRun(run);
  await run.populate('task', 'title status');
  res.json(run);
}));

r.post('/runs/:id/cancel', ah(async (req, res) => {
  const run = await AgentRun.findById(req.params.id);
  if (!run) throw notFound('Run');
  if (ACTIVE.includes(run.status)) {
    try { await bridge('POST', `/runs/${run.bridgeRunId}/cancel`, {}); } catch (err) { if (err.status !== 404 && err.code !== 'bridge_offline') throw err; }
    run.status = 'cancelled';
    run.error = run.error || 'Cancelled by user';
    run.endedAt = new Date();
    await run.save();
    await onRunFinished(run);
  }
  res.json(run);
}));

// semi-automatic agents: the user pastes the answer back
r.post('/runs/:id/result', ah(async (req, res) => {
  const text = String(req.body?.output || '').trim();
  if (!text) throw badRequest('output is required');
  const run = await AgentRun.findById(req.params.id);
  if (!run) throw notFound('Run');
  run.output = `${run.output ? `${run.output}\n\n` : ''}${text}`;
  if (ACTIVE.includes(run.status)) {
    if (run.bridgeRunId) await bridge('POST', `/runs/${run.bridgeRunId}/cancel`, {}).catch(() => {});
    run.status = 'completed';
    run.error = '';
    run.endedAt = new Date();
  }
  await run.save();
  await onRunFinished(run);
  res.json(run);
}));

export default r;
