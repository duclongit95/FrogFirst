import { Router } from 'express';
import { Goal, Task, TimeLog, AgentRun } from '../models/index.js';
import { ah, notFound, badRequest } from '../lib/errors.js';
import { pick } from '../lib/pick.js';
import { getSettings } from '../lib/settings.js';
import { annotateTasks, suggestFrog, OPEN_STATUSES } from '../logic/priority.js';
import { ymd } from '../lib/dates.js';
import { stopTimer } from '../lib/timer.js';

const afterDoneHooks = [];
/** Other modules (pomodoro) register cleanup to run when a task is completed. */
export const onTaskDone = (fn) => afterDoneHooks.push(fn);

const FIELDS = ['title', 'description', 'goal', 'keyArea', 'parent', 'abcde', 'abcdeRank', 'consequence', 'impact', 'effort',
  'quadrant', 'dueDate', 'plannedDate', 'timeBlock', 'estimateMin', 'status', 'frogDate', 'order', 'tags', 'workdir'];

const r = Router();

/** Load every task, annotated with value / top20 / quadrant (computed over all open tasks). */
export async function loadAnnotated() {
  const [tasks, goals, settings] = await Promise.all([Task.find().lean(), Goal.find().lean(), getSettings()]);
  const goalMap = new Map(goals.map((g) => [String(g._id), g]));
  return { tasks: annotateTasks(tasks, goalMap, { urgentDays: settings.urgentDays }), goals, settings };
}

r.get('/', ah(async (req, res) => {
  const { status = 'open', goal, q, plannedDate } = req.query;
  let { tasks } = await loadAnnotated();
  if (status === 'open') tasks = tasks.filter((t) => OPEN_STATUSES.includes(t.status));
  else if (status !== 'all') tasks = tasks.filter((t) => t.status === status);
  if (goal) tasks = tasks.filter((t) => (goal === 'none' ? !t.goal : String(t.goal) === goal));
  if (plannedDate) tasks = tasks.filter((t) => t.plannedDate === plannedDate);
  if (q) {
    const needle = String(q).toLowerCase();
    tasks = tasks.filter((t) => `${t.title} ${t.description} ${(t.tags || []).join(' ')}`.toLowerCase().includes(needle));
  }
  tasks.sort((a, b) => (a.order ?? 0) - (b.order ?? 0) || new Date(a.createdAt) - new Date(b.createdAt));
  res.json(tasks);
}));

r.get('/frog', ah(async (req, res) => {
  const date = req.query.date || ymd();
  const { tasks } = await loadAnnotated();
  const frog = tasks.find((t) => t.frogDate === date && t.status !== 'archived') || null;
  res.json({ date, frog, suggestion: frog ? null : suggestFrog(tasks) });
}));

// Bulk reorder / re-label: [{ id, order?, abcde?, abcdeRank?, plannedDate?, timeBlock?, quadrant? }]
r.post('/bulk', ah(async (req, res) => {
  const items = Array.isArray(req.body?.items) ? req.body.items : [];
  const ALLOWED = ['order', 'abcde', 'abcdeRank', 'plannedDate', 'timeBlock', 'quadrant', 'frogDate', 'status'];
  const ops = items.filter((it) => it?.id).map((it) => ({
    updateOne: { filter: { _id: it.id }, update: { $set: normalise(pick(it, ALLOWED)) } },
  }));
  if (ops.length) await Task.bulkWrite(ops);
  res.json({ ok: true, updated: ops.length });
}));

r.get('/:id', ah(async (req, res) => {
  const { tasks } = await loadAnnotated();
  const task = tasks.find((t) => String(t._id) === req.params.id);
  if (!task) throw notFound('Task');
  res.json({ ...task, subtasks: tasks.filter((t) => String(t.parent) === req.params.id) });
}));

function normalise(body) {
  const data = pick(body, FIELDS);
  for (const k of ['goal', 'parent', 'abcde', 'quadrant', 'dueDate', 'plannedDate', 'timeBlock', 'frogDate', 'abcdeRank', 'estimateMin']) {
    if (data[k] === '') data[k] = null;
  }
  return data;
}

r.post('/', ah(async (req, res) => {
  const data = normalise(req.body);
  if (!data.title?.trim()) throw badRequest('Title is required');
  if (data.parent) {
    const parent = await Task.findById(data.parent).lean();
    if (!parent) throw notFound('Parent task');
    data.goal ??= parent.goal;
  }
  const task = await Task.create(data);
  res.status(201).json(task);
}));

r.patch('/:id', ah(async (req, res) => {
  const data = normalise(req.body);
  const task = await Task.findById(req.params.id);
  if (!task) throw notFound('Task');
  if (data.status && data.status !== task.status) {
    data.completedAt = data.status === 'done' ? new Date() : null;
  }
  // only one frog per day
  if (data.frogDate) await Task.updateMany({ frogDate: data.frogDate, _id: { $ne: task._id } }, { $set: { frogDate: null } });
  const becameDone = data.status === 'done' && task.status !== 'done';
  task.set(data);
  await task.save();
  if (becameDone) {
    await stopTimer({ taskId: task._id });
    for (const fn of afterDoneHooks) await fn(task);
  }
  res.json(task);
}));

r.delete('/:id', ah(async (req, res) => {
  const task = await Task.findById(req.params.id);
  if (!task) throw notFound('Task');
  const ids = [task._id, ...(await Task.find({ parent: task._id }).distinct('_id'))];
  await Promise.all([
    Task.deleteMany({ _id: { $in: ids } }),
    TimeLog.deleteMany({ task: { $in: ids } }),
    AgentRun.deleteMany({ task: { $in: ids } }),
  ]);
  res.json({ ok: true, deleted: ids.length });
}));

export default r;
