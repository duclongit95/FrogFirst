// Pure helpers for the Claude daily review & plan: context with short keys, prompt,
// JSON extraction and normalisation of Claude's answer. No I/O.
import { compareAbcde, isOpen } from './priority.js';

export const AGENT_IDS = ['codex', 'claude', 'agy', 'chatgpt-desktop', 'm365-copilot', 'antigravity', 'ollama', 'lmstudio', 'gemini'];
const LETTERS = ['A', 'B', 'C', 'D', 'E'];
const HHMM = /^([01]\d|2[0-3]):([0-5]\d)$/;
const MAX_TASKS = 80;

const idOf = (v) => (v == null ? null : String(v._id ?? v));
const str = (v, max = 400) => (typeof v === 'string' ? v.trim().slice(0, max) : '');
const toMin = (hm) => { const m = HHMM.exec(hm || ''); return m ? Number(m[1]) * 60 + Number(m[2]) : null; };
const toHm = (min) => `${String(Math.floor(min / 60) % 24).padStart(2, '0')}:${String(min % 60).padStart(2, '0')}`;
const clampInt = (v, lo, hi, dflt) => { const n = Math.round(Number(v)); return Number.isFinite(n) ? Math.min(hi, Math.max(lo, n)) : dflt; };

/** Normalise "9:5", "09:05:00", 905 → "09:05" (or null). */
export function normHm(v) {
  if (typeof v === 'number' && v >= 0 && v < 2400) v = `${Math.floor(v / 100)}:${v % 100}`;
  const m = /^\s*(\d{1,2})[:h.](\d{1,2})/.exec(String(v ?? ''));
  if (!m) return null;
  const h = Number(m[1]); const mi = Number(m[2]);
  if (h > 23 || mi > 59) return null;
  return `${String(h).padStart(2, '0')}:${String(mi).padStart(2, '0')}`;
}

/**
 * Build the context sent to Claude. Tasks are open top-level tasks, overdue/urgent first then ABCDE,
 * capped at 80. Returns short-key maps so ids never leak into the prompt.
 */
export function buildPlanContext({ date, tasks, goals, settings, doneRecent = [], yesterdayFrog = null, note = '', now = new Date() }) {
  const open = tasks.filter((t) => !t.parent && isOpen(t));
  const subCount = new Map();
  for (const t of tasks) if (t.parent && isOpen(t)) subCount.set(idOf(t.parent), (subCount.get(idOf(t.parent)) || 0) + 1);
  const overdue = (t) => t.dueDate && new Date(t.dueDate) < new Date(`${date}T00:00:00`);
  const sorted = [...open].sort((a, b) => {
    const pa = overdue(a) ? 0 : a.urgent ? 1 : 2;
    const pb = overdue(b) ? 0 : b.urgent ? 1 : 2;
    return pa - pb || compareAbcde(a, b);
  }).slice(0, MAX_TASKS);

  const activeGoals = goals.filter((g) => g.status === 'active');
  const goalKey = new Map(); const goalById = {};
  activeGoals.forEach((g, i) => { goalKey.set(idOf(g), `G${i + 1}`); goalById[`G${i + 1}`] = idOf(g); });
  const taskKey = new Map(); const taskById = {};
  sorted.forEach((t, i) => { taskKey.set(idOf(t), `T${i + 1}`); taskById[`T${i + 1}`] = idOf(t); });

  const payload = {
    date,
    now: now.toISOString(),
    workdayStart: settings.workdayStart || '08:30',
    capacityMin: settings.aiPlanCapacityMin || 360,
    pomodoro: { workMin: settings.pomodoroWork || 25, shortBreakMin: settings.pomodoroShortBreak || 5, longBreakMin: settings.pomodoroLongBreak || 15, longEvery: settings.pomodoroLongEvery || 4 },
    yesterdayFrog: yesterdayFrog ? { title: yesterdayFrog.title, eaten: yesterdayFrog.status === 'done' } : null,
    goals: activeGoals.map((g) => ({
      key: goalKey.get(idOf(g)), title: g.title, horizon: g.horizon, priority: g.priority, keyArea: g.keyArea || undefined,
      deadline: g.deadline ? new Date(g.deadline).toISOString().slice(0, 10) : undefined, progressPct: g.progress ?? undefined,
    })),
    tasks: sorted.map((t) => ({
      key: taskKey.get(idOf(t)), title: t.title, goal: goalKey.get(idOf(t.goal)) || undefined, abcde: t.abcde || undefined,
      rank: t.abcdeRank || undefined, impact: t.impact, effort: t.effort, value: t.value, top20: t.top20 || undefined,
      due: t.dueDate ? new Date(t.dueDate).toISOString().slice(0, 10) : undefined, overdue: overdue(t) || undefined,
      urgent: t.urgent || undefined, quadrant: t.effectiveQuadrant, estimateMin: t.estimateMin || undefined, status: t.status,
      plannedDate: t.plannedDate || undefined, consequence: str(t.consequence, 160) || undefined,
      description: str(t.description, 200) || undefined, subtasks: subCount.get(idOf(t)) || undefined, pomodorosDone: t.pomodoros || undefined,
    })),
    doneLast7Days: doneRecent.slice(0, 40).map((t) => ({ title: t.title, doneAt: t.completedAt ? new Date(t.completedAt).toISOString().slice(0, 10) : undefined })),
    note: str(note, 1000) || undefined,
  };
  return { payload, taskById, goalById, taskKeyById: Object.fromEntries(taskKey), goalKeyById: Object.fromEntries(goalKey) };
}

const SCHEMA = `{ "summary": "", "frog": {"task":"T1","reason":""},
  "schedule": [{"task":"T1","start":"08:30","end":"10:25","pomodoros":4,"abcde":"A","rank":1,"reason":""}],
  "delegate": [{"task":"T5","agent":"codex|claude|agy|chatgpt-desktop|antigravity|ollama","reason":""}],
  "defer": [{"task":"T7","reason":""}], "eliminate": [{"task":"T9","reason":""}],
  "goals": [{"goal":"G1","status":"on_track|at_risk|stalled","comment":""}],
  "newTasks": [{"title":"","goal":"G1","abcde":"B","estimateMin":50,"reason":""}],
  "risks": [""], "tips": [""] }`;

const LANG = { vi: 'Vietnamese', en: 'English' };

export function buildPlanPrompt({ payload, language = 'vi', feedback = '', previousPlan = null }) {
  const parts = [
    'You are an expert personal productivity coach using Brian Tracy\'s methods. Review my tasks and plan my day.',
    '',
    'Rules to apply:',
    '- Eat That Frog: pick ONE frog – the most important, usually hardest A task with the biggest consequence – and schedule it FIRST, at the start of the workday.',
    '- ABCDE: A = must (serious consequences), B = should, C = nice, D = delegate, E = eliminate. Never start a B while an A is undone. Rank inside a letter (A1, A2…).',
    '- 80/20: favour top20 / high-value tasks and tasks that move goals forward; do not fill the day with low-value work.',
    '- Eisenhower: Q1 do now, Q2 schedule (protect it), Q3 delegate (suggest an AI agent), Q4 eliminate.',
    '- Pomodoro: time blocks are multiples of pomodoros (work + short break, long break every N); a 25-min pomodoro needs ~30 min with its break.',
    '- Respect capacityMin (total scheduled minutes must not exceed it), start at workdayStart, leave buffers, no overlapping blocks.',
    '- Overdue and urgent tasks must be scheduled, deferred with a reason, or delegated – never silently ignored.',
    '- Only use task keys (T1…) and goal keys (G1…) that exist in the data. Each task appears at most once in schedule.',
    `- Write every human-readable text (summary, reasons, comments, risks, tips, newTasks titles) in ${LANG[language] || LANG.vi}. Be concise.`,
    '',
    'Reply with ONLY one JSON object, no prose before or after, following exactly this schema:',
    SCHEMA,
    '',
    'Data:',
    '```json',
    JSON.stringify(payload),
    '```',
  ];
  if (previousPlan) {
    parts.push('', 'This is my previous plan for the same day (same keys). I want a SUBSTANTIALLY DIFFERENT alternative – a different frog or a clearly different schedule/strategy – taking my feedback into account:', '```json', JSON.stringify(previousPlan), '```');
  }
  if (feedback?.trim()) parts.push('', `My feedback: ${feedback.trim().slice(0, 1500)}`);
  return parts.join('\n');
}

/** Extract a JSON object from model output: prefer a ```json fenced block, else first "{" .. last "}". */
export function extractJson(text) {
  const s = String(text || '');
  const fence = /```(?:json)?\s*([\s\S]*?)```/gi;
  let m;
  while ((m = fence.exec(s))) {
    const body = m[1].trim();
    if (body.startsWith('{')) { try { return JSON.parse(body); } catch { /* try next */ } }
  }
  const a = s.indexOf('{'); const b = s.lastIndexOf('}');
  if (a === -1 || b <= a) throw new Error('No JSON object found in the output');
  try { return JSON.parse(s.slice(a, b + 1)); } catch (err) { throw new Error(`Invalid JSON in the output: ${err.message}`); }
}

const arr = (v, max = 50) => (Array.isArray(v) ? v.slice(0, max) : []);

/**
 * Turn Claude's JSON into a safe plan with real ids.
 * @param {object} raw parsed JSON
 * @param {object} ctx { taskById: {T1: id}, goalById: {G1: id}, tasks: Map<id, task>, workdayStart, capacityMin, pomodoroWork }
 */
export function normalizePlan(raw, ctx) {
  const { taskById, goalById, tasks, workdayStart = '08:30', pomodoroWork = 25 } = ctx;
  const tid = (k) => { const key = String(k ?? '').trim().toUpperCase(); return taskById[key] || null; };
  const gid = (k) => { const key = String(k ?? '').trim().toUpperCase(); return goalById[key] || null; };
  const letter = (v, dflt = null) => (LETTERS.includes(String(v).toUpperCase()) ? String(v).toUpperCase() : dflt);
  const info = (id) => { const t = tasks.get(id); return t ? { title: t.title, abcde: t.abcde || null, estimateMin: t.estimateMin || null } : null; };
  const r = raw && typeof raw === 'object' ? raw : {};

  const frogId = tid(r.frog?.task);
  const frog = frogId ? { task: frogId, reason: str(r.frog?.reason) } : null;

  const seen = new Set();
  let schedule = [];
  for (const it of arr(r.schedule, 40)) {
    const id = tid(it?.task);
    if (!id || seen.has(id)) continue;
    const start = normHm(it.start);
    if (!start) continue;
    let end = normHm(it.end);
    const t = tasks.get(id);
    if (!end || toMin(end) <= toMin(start)) end = toHm(toMin(start) + Math.max(15, t?.estimateMin || pomodoroWork * 2));
    seen.add(id);
    schedule.push({
      task: id, start, end, pomodoros: clampInt(it.pomodoros, 0, 16, Math.max(1, Math.round((toMin(end) - toMin(start)) / (pomodoroWork + 5)))),
      abcde: letter(it.abcde, t?.abcde || null), rank: it.rank == null ? null : clampInt(it.rank, 1, 99, null), reason: str(it.reason, 300),
    });
  }
  // the frog must be in the schedule – put it first at the start of the day
  if (frog && !seen.has(frog.task)) {
    const t = tasks.get(frog.task);
    const startMin = toMin(normHm(workdayStart) || '08:30');
    const dur = Math.max(25, t?.estimateMin || pomodoroWork * 2);
    schedule.push({ task: frog.task, start: toHm(startMin), end: toHm(startMin + dur), pomodoros: Math.max(1, Math.round(dur / (pomodoroWork + 5))), abcde: t?.abcde || 'A', rank: 1, reason: frog.reason, autoAdded: true });
  }
  schedule = schedule.sort((a, b) => toMin(a.start) - toMin(b.start)).map((s, i) => ({ ...s, order: i }));

  const list = (key, extra = () => ({})) => {
    const out = []; const s = new Set();
    for (const it of arr(r[key], 40)) {
      const id = tid(it?.task);
      if (!id || s.has(id)) continue;
      s.add(id);
      out.push({ task: id, reason: str(it.reason, 300), ...extra(it) });
    }
    return out;
  };
  const delegate = list('delegate', (it) => ({ agent: AGENT_IDS.includes(String(it.agent || '').toLowerCase()) ? String(it.agent).toLowerCase() : null }));
  const defer = list('defer');
  const eliminate = list('eliminate');

  const goals = [];
  for (const g of arr(r.goals, 30)) {
    const id = gid(g?.goal);
    if (!id || goals.some((x) => x.goal === id)) continue;
    goals.push({ goal: id, status: ['on_track', 'at_risk', 'stalled'].includes(g.status) ? g.status : 'on_track', comment: str(g.comment, 300) });
  }
  const newTasks = arr(r.newTasks, 10).filter((n) => str(n?.title)).map((n) => ({
    title: str(n.title, 200), goal: gid(n.goal), abcde: letter(n.abcde, 'B'), estimateMin: clampInt(n.estimateMin, 5, 480, 50), reason: str(n.reason, 300),
  }));
  const strings = (v) => arr(v, 10).map((x) => str(x, 300)).filter(Boolean);

  const ids = new Set([frog?.task, ...schedule.map((s) => s.task), ...delegate.map((d) => d.task), ...defer.map((d) => d.task), ...eliminate.map((d) => d.task)].filter(Boolean));
  return {
    summary: str(r.summary, 1500),
    frog,
    schedule,
    delegate, defer, eliminate, goals, newTasks,
    risks: strings(r.risks), tips: strings(r.tips),
    totalMinutes: schedule.reduce((s, x) => s + (toMin(x.end) - toMin(x.start)), 0),
    tasks: Object.fromEntries([...ids].map((id) => [id, info(id)]).filter(([, v]) => v)),
  };
}

/** Convert a normalised plan back to short keys (for "make a different plan" prompts). */
export function planToKeys(plan, taskKeyById, goalKeyById) {
  const tk = (id) => taskKeyById[id] || null; const gk = (id) => goalKeyById[id] || null;
  return {
    summary: plan.summary,
    frog: plan.frog ? { task: tk(plan.frog.task), reason: plan.frog.reason } : null,
    schedule: plan.schedule.map((s) => ({ task: tk(s.task), start: s.start, end: s.end, pomodoros: s.pomodoros, abcde: s.abcde })).filter((s) => s.task),
    delegate: plan.delegate.map((d) => ({ task: tk(d.task), agent: d.agent })).filter((d) => d.task),
    defer: plan.defer.map((d) => ({ task: tk(d.task) })).filter((d) => d.task),
    eliminate: plan.eliminate.map((d) => ({ task: tk(d.task) })).filter((d) => d.task),
    newTasks: plan.newTasks.map((n) => ({ title: n.title, goal: gk(n.goal), abcde: n.abcde })),
  };
}

// ---------------------------------------------------------------- ✨ single-task assist

export function buildAssistPrompt({ task, goal = null, steps = [], settings = {}, language = 'vi' }) {
  const data = {
    title: task.title, description: str(task.description, 1500) || undefined, goal: goal ? { title: goal.title, priority: goal.priority, horizon: goal.horizon } : undefined,
    keyArea: task.keyArea || undefined, due: task.dueDate ? new Date(task.dueDate).toISOString().slice(0, 10) : undefined,
    current: { abcde: task.abcde || null, impact: task.impact, effort: task.effort, estimateMin: task.estimateMin ?? null, consequence: task.consequence || '' },
    existingSteps: steps.map((s) => s.title),
    pomodoroMin: settings.pomodoroWork || 25,
  };
  return [
    'You are a productivity coach (Brian Tracy: Eat That Frog, ABCDE, 80/20, salami slicing). Assess this single task.',
    '- abcde: A must (serious consequences) … E eliminate. impact & effort: integers 1–10. estimateMin: realistic total minutes.',
    '- consequence: one sentence – what happens if it is not done.',
    `- steps: 3–8 concrete next actions, each about one pomodoro (${data.pomodoroMin} min), each starting with a verb. Do not repeat existing steps.`,
    `- reasoning: 1–3 sentences. Write consequence, steps and reasoning in ${LANG[language] || LANG.vi}.`,
    'Do not read or change any files. Reply with ONLY this JSON:',
    '{ "abcde": "A", "impact": 8, "effort": 5, "estimateMin": 120, "consequence": "", "steps": [""], "reasoning": "" }',
    '',
    '```json',
    JSON.stringify(data),
    '```',
  ].join('\n');
}

export function normalizeAssist(raw) {
  const r = raw && typeof raw === 'object' ? raw : {};
  const steps = arr(r.steps, 8).map((s) => str(typeof s === 'string' ? s : s?.title, 200)).filter(Boolean);
  return {
    abcde: LETTERS.includes(String(r.abcde).toUpperCase()) ? String(r.abcde).toUpperCase() : null,
    impact: clampInt(r.impact, 1, 10, null),
    effort: clampInt(r.effort, 1, 10, null),
    estimateMin: clampInt(r.estimateMin, 5, 2400, null),
    consequence: str(r.consequence, 400),
    steps,
    reasoning: str(r.reasoning, 800),
  };
}
