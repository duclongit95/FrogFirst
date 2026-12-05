import { Router } from 'express';
import { Task, TimeLog } from '../models/index.js';
import { ah, notFound, badRequest } from '../lib/errors.js';
import { activeTimer, startTimer, stopTimer } from '../lib/timer.js';
import { parseYmd, addDays } from '../lib/dates.js';

const r = Router();

r.get('/timer', ah(async (_req, res) => res.json({ active: await activeTimer() })));

r.post('/timer/start', ah(async (req, res) => {
  const { task = null, kind = 'free', note = '' } = req.body;
  if (task && !(await Task.exists({ _id: task }))) throw notFound('Task');
  res.json({ active: await startTimer({ taskId: task, kind, note }) });
}));

r.post('/timer/stop', ah(async (req, res) => {
  const stopped = await stopTimer({ note: req.body?.note });
  res.json({ stopped, active: null });
}));

// ---- time logs ----
r.get('/timelogs', ah(async (req, res) => {
  const filter = {};
  if (req.query.from || req.query.to) {
    filter.start = {};
    if (req.query.from) filter.start.$gte = parseYmd(req.query.from);
    if (req.query.to) filter.start.$lt = parseYmd(addDays(req.query.to, 1));
  }
  if (req.query.task) filter.task = req.query.task;
  res.json(await TimeLog.find(filter).sort({ start: -1 }).limit(1000).populate('task', 'title abcde').lean());
}));

r.post('/timelogs', ah(async (req, res) => {
  const { task = null, start, end, kind = 'free', note = '' } = req.body;
  if (!start || !end || new Date(end) <= new Date(start)) throw badRequest('start and end are required, end > start');
  res.status(201).json(await TimeLog.create({ task, start, end, kind, note }));
}));

r.delete('/timelogs/:id', ah(async (req, res) => {
  const log = await TimeLog.findByIdAndDelete(req.params.id);
  if (!log) throw notFound('Time log');
  res.json({ ok: true });
}));

export default r;
