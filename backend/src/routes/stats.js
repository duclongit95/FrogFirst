import { Router } from 'express';
import { TimeLog } from '../models/index.js';
import { ah, badRequest } from '../lib/errors.js';
import { loadAnnotated } from './tasks.js';
import { paretoCurve, topValueShare, suggestFrog, isOpen, compareAbcde } from '../logic/priority.js';
import { weekReport, valueByGoal, logMinutes } from '../logic/reports.js';
import { ymd, weekStart, parseYmd, addDays, isYmd } from '../lib/dates.js';

const r = Router();

async function logsBetween(fromYmd, toYmdInclusive) {
  return TimeLog.find({ start: { $gte: parseYmd(fromYmd), $lt: parseYmd(addDays(toYmdInclusive, 1)) } }).lean();
}

r.get('/today', ah(async (req, res) => {
  const date = isYmd(req.query.date) ? req.query.date : ymd();
  const { tasks, settings } = await loadAnnotated();
  const top = tasks.filter((t) => !t.parent && t.status !== 'archived');
  const frog = top.find((t) => t.frogDate === date) || null;
  const planned = top.filter((t) => t.plannedDate === date || t.frogDate === date);
  const doneToday = planned.filter((t) => t.status === 'done').length;
  const logs = await logsBetween(date, date);
  const openList = top.filter((t) => isOpen(t)).sort(compareAbcde);
  res.json({
    date,
    frog,
    frogSuggestion: frog ? null : suggestFrog(tasks),
    progress: { done: doneToday, total: planned.length, pct: planned.length ? Math.round((doneToday / planned.length) * 100) : 0 },
    plannedMinutes: planned.filter(isOpen).reduce((s, t) => s + (t.estimateMin || 0), 0),
    workedMinutes: Math.round(logs.reduce((s, l) => s + logMinutes(l), 0)),
    pomodoros: logs.filter((l) => l.kind === 'pomodoro' && l.pomodoroCompleted).length,
    capacityMin: settings.aiPlanCapacityMin,
    tasks: openList,
    doneTasks: top.filter((t) => t.status === 'done' && t.completedAt && ymd(t.completedAt) === date),
  });
}));

r.get('/pareto', ah(async (_req, res) => {
  const { tasks, goals } = await loadAnnotated();
  const ws = weekStart(ymd());
  const report = weekReport({ weekStart: ws, logs: await logsBetween(ws, addDays(ws, 6)), tasks });
  const curve = paretoCurve(tasks);
  res.json({
    curve,
    topShare: topValueShare(tasks),
    openCount: curve.length,
    topCount: curve.filter((p) => p.top).length,
    weekTopTimePct: report.topPct,
    weekMinutes: report.totalMinutes,
    byGoal: valueByGoal(tasks, goals),
  });
}));

r.get('/week', ah(async (req, res) => {
  const start = weekStart(isYmd(req.query.start) ? req.query.start : ymd());
  if (!isYmd(start)) throw badRequest('Invalid start');
  const { tasks } = await loadAnnotated();
  res.json(weekReport({ weekStart: start, logs: await logsBetween(start, addDays(start, 6)), tasks }));
}));

export default r;
