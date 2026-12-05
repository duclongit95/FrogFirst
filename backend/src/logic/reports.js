// Pure aggregation helpers for Today / Pareto / weekly reports.
import { ymd, addDays } from '../lib/dates.js';

/** Minutes of a time log; open logs count up to `now`. Never negative. */
export function logMinutes(log, now = new Date()) {
  const start = new Date(log.start).getTime();
  const end = log.end ? new Date(log.end).getTime() : now.getTime();
  return Math.max(0, (end - start) / 60000);
}

const idOf = (v) => (v == null ? null : String(v._id ?? v));

/**
 * Weekly report.
 * @param {object} p
 * @param {string} p.weekStart YYYY-MM-DD (Monday)
 * @param {object[]} p.logs time logs whose start falls inside the week
 * @param {object[]} p.tasks annotated tasks (value/top20/effectiveQuadrant)
 * @param {Date} [p.now]
 */
export function weekReport({ weekStart, logs, tasks, now = new Date() }) {
  const days = Array.from({ length: 7 }, (_, i) => addDays(weekStart, i));
  const weekEnd = days[6];
  const taskById = new Map(tasks.map((t) => [idOf(t), t]));
  // sub-task time is attributed to its top-level parent for top20 / quadrant purposes
  const rootOf = (t) => (t?.parent ? taskById.get(idOf(t.parent)) || t : t);

  const daily = days.map((date) => ({ date, top20: 0, other: 0 }));
  const byAbcde = { A: 0, B: 0, C: 0, D: 0, E: 0, none: 0 };
  const byQuadrant = { Q1: 0, Q2: 0, Q3: 0, Q4: 0, none: 0 };
  const minutesByTask = new Map();
  let total = 0; let topMinutes = 0; let pomodoros = 0; let interruptions = 0;

  for (const log of logs) {
    const date = ymd(log.start);
    const di = days.indexOf(date);
    if (di === -1) continue;
    const min = logMinutes(log, now);
    const task = rootOf(taskById.get(idOf(log.task)));
    total += min;
    if (task?.top20) { daily[di].top20 += min; topMinutes += min; } else daily[di].other += min;
    byAbcde[task?.abcde || 'none'] += min;
    byQuadrant[task?.effectiveQuadrant || 'none'] += min;
    if (log.task) minutesByTask.set(idOf(log.task), (minutesByTask.get(idOf(log.task)) || 0) + min);
    if (log.kind === 'pomodoro' && log.pomodoroCompleted) pomodoros += 1;
    interruptions += log.interruptions || 0;
  }

  const inWeek = (d) => d && ymd(d) >= weekStart && ymd(d) <= weekEnd;
  const done = tasks.filter((t) => t.status === 'done' && inWeek(t.completedAt));
  const frogs = tasks.filter((t) => t.frogDate && t.frogDate >= weekStart && t.frogDate <= weekEnd);
  const frogsEaten = frogs.filter((t) => t.status === 'done').length;

  // estimate accuracy over finished tasks with an estimate and logged time
  const acc = [];
  for (const t of done) {
    const est = Number(t.estimateMin);
    const actual = minutesByTask.get(idOf(t)) || 0;
    if (est > 0 && actual > 0) acc.push(Math.max(0, 1 - Math.abs(actual - est) / est));
  }

  const r = (n) => Math.round(n);
  return {
    weekStart, weekEnd,
    totalMinutes: r(total),
    topMinutes: r(topMinutes),
    topPct: total ? Math.round((topMinutes / total) * 100) : 0,
    frogsEaten, frogsSet: frogs.length,
    pomodoros, interruptions,
    doneCount: done.length,
    estimateAccuracy: acc.length ? Math.round((acc.reduce((a, b) => a + b, 0) / acc.length) * 100) : null,
    estimateSamples: acc.length,
    daily: daily.map((d) => ({ ...d, top20: r(d.top20), other: r(d.other) })),
    byAbcde: Object.fromEntries(Object.entries(byAbcde).map(([k, v]) => [k, r(v)])),
    byQuadrant: Object.fromEntries(Object.entries(byQuadrant).map(([k, v]) => [k, r(v)])),
  };
}

/** Sum of open top-level task value per goal (null key = no goal). */
export function valueByGoal(tasks, goals) {
  const map = new Map();
  for (const t of tasks) {
    if (t.parent || !['todo', 'doing', 'ai_running', 'review'].includes(t.status)) continue;
    const k = idOf(t.goal) || 'none';
    map.set(k, (map.get(k) || 0) + (t.value || 0));
  }
  const goalById = new Map(goals.map((g) => [idOf(g), g]));
  return [...map.entries()]
    .map(([k, v]) => ({ goal: k === 'none' ? null : k, title: goalById.get(k)?.title ?? null, color: goalById.get(k)?.color ?? null, value: Math.round(v * 100) / 100 }))
    .sort((a, b) => b.value - a.value);
}
