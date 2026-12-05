import { Router } from 'express';
import { Goal, Task } from '../models/index.js';
import { ah, notFound } from '../lib/errors.js';
import { pick } from '../lib/pick.js';

const FIELDS = ['title', 'description', 'horizon', 'keyArea', 'priority', 'deadline', 'color', 'status'];
const r = Router();

r.get('/', ah(async (_req, res) => {
  const goals = await Goal.find().sort({ status: 1, priority: -1, createdAt: 1 }).lean();
  // progress = done / (all non-archived top-level tasks) per goal
  const stats = await Task.aggregate([
    { $match: { goal: { $ne: null }, parent: null, status: { $ne: 'archived' } } },
    { $group: { _id: '$goal', total: { $sum: 1 }, done: { $sum: { $cond: [{ $eq: ['$status', 'done'] }, 1, 0] } } } },
  ]);
  const byId = new Map(stats.map((s) => [String(s._id), s]));
  res.json(goals.map((g) => {
    const s = byId.get(String(g._id)) || { total: 0, done: 0 };
    return { ...g, taskCount: s.total, doneCount: s.done, progress: s.total ? Math.round((s.done / s.total) * 100) : 0 };
  }));
}));

r.post('/', ah(async (req, res) => {
  const goal = await Goal.create(pick(req.body, FIELDS));
  res.status(201).json(goal);
}));

r.patch('/:id', ah(async (req, res) => {
  const goal = await Goal.findByIdAndUpdate(req.params.id, { $set: pick(req.body, FIELDS) }, { new: true, runValidators: true });
  if (!goal) throw notFound('Goal');
  res.json(goal);
}));

r.delete('/:id', ah(async (req, res) => {
  const goal = await Goal.findByIdAndDelete(req.params.id);
  if (!goal) throw notFound('Goal');
  await Task.updateMany({ goal: goal._id }, { $set: { goal: null } });
  res.json({ ok: true });
}));

export default r;
