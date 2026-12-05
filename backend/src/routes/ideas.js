import { Router } from 'express';
import { Idea, IdeaRun } from '../models/index.js';
import { ah, badRequest, notFound } from '../lib/errors.js';
import { startIdeas, syncIdeaRun, cancelIdeaRun, convertIdea } from '../lib/ideas.js';
import { checkAgent } from '../lib/claude.js';

const r = Router();
const RUN_FIELDS = '-raw -avoid';

r.get('/', ah(async (req, res) => {
  const filter = req.query.status && req.query.status !== 'all' ? { status: req.query.status } : { status: { $ne: 'dismissed' } };
  res.json(await Idea.find(filter).sort({ createdAt: -1 }).limit(200).populate('goal', 'title status').lean());
}));

r.get('/counts', ah(async (_req, res) => {
  const rows = await Idea.aggregate([{ $group: { _id: '$status', n: { $sum: 1 } } }]);
  res.json(Object.fromEntries(rows.map((x) => [x._id, x.n])));
}));

// latest run (synced) – lets the page resume a running request after a reload
r.get('/runs/latest', ah(async (_req, res) => {
  const run = await IdeaRun.findOne().sort({ createdAt: -1 });
  if (!run) return res.json(null);
  await syncIdeaRun(run);
  res.json(await IdeaRun.findById(run._id, RUN_FIELDS).lean());
}));

r.get('/runs/:id/raw', ah(async (req, res) => {
  const run = await IdeaRun.findById(req.params.id, 'raw error hint').lean();
  if (!run) throw notFound('Idea run');
  res.json(run);
}));

r.post('/generate', ah(async (req, res) => {
  const run = await startIdeas({ focus: String(req.body?.focus || ''), count: Math.min(10, Number(req.body?.count) || 5), agent: checkAgent(req.body?.agent) });
  res.status(201).json(await IdeaRun.findById(run._id, RUN_FIELDS).lean());
}));

r.post('/runs/:id/cancel', ah(async (req, res) => {
  const run = await IdeaRun.findById(req.params.id);
  if (!run) throw notFound('Idea run');
  await cancelIdeaRun(run);
  res.json(await IdeaRun.findById(run._id, RUN_FIELDS).lean());
}));

r.patch('/:id', ah(async (req, res) => {
  const status = req.body?.status;
  if (!['new', 'saved', 'dismissed'].includes(status)) throw badRequest('status must be new, saved or dismissed');
  const idea = await Idea.findById(req.params.id);
  if (!idea) throw notFound('Idea');
  if (idea.status === 'converted') throw badRequest('This idea is already a goal');
  idea.status = status;
  await idea.save();
  res.json(idea);
}));

r.post('/:id/convert', ah(async (req, res) => {
  const idea = await Idea.findById(req.params.id);
  if (!idea) throw notFound('Idea');
  const { goal, tasks } = await convertIdea(idea);
  res.status(201).json({ idea, goal, tasks });
}));

r.delete('/:id', ah(async (req, res) => {
  const idea = await Idea.findByIdAndDelete(req.params.id);
  if (!idea) throw notFound('Idea');
  res.json({ ok: true });
}));

export default r;
