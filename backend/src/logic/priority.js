// Pure prioritisation logic: Pareto 80/20, Eisenhower matrix, frog suggestion.
// No database or I/O here so everything is unit-testable with `node --test`.

export const OPEN_STATUSES = ['todo', 'doing', 'ai_running', 'review'];
export const ABCDE = ['A', 'B', 'C', 'D', 'E'];

export const GOAL_WEIGHT = { 1: 1.0, 2: 1.25, 3: 1.5 };
export const NO_GOAL_WEIGHT = 0.9;
export const ABCDE_WEIGHT = { A: 1.5, B: 1.15, C: 0.8, D: 0.6, E: 0.3 };
export const UNLABELLED_WEIGHT = 1.0;

const idOf = (v) => (v == null ? null : String(v._id ?? v.id ?? v));

export function isOpen(task) {
  return OPEN_STATUSES.includes(task.status ?? 'todo');
}

export function goalWeight(goal) {
  if (!goal) return NO_GOAL_WEIGHT;
  return GOAL_WEIGHT[goal.priority] ?? GOAL_WEIGHT[1];
}

export function abcdeWeight(abcde) {
  return ABCDE_WEIGHT[abcde] ?? UNLABELLED_WEIGHT;
}

const clamp = (n, lo, hi, fallback) => {
  const x = Number(n);
  if (!Number.isFinite(x)) return fallback;
  return Math.min(hi, Math.max(lo, x));
};

/** value = impact / effort × goalWeight × abcdeWeight */
export function taskValue(task, goal) {
  const impact = clamp(task.impact, 1, 10, 5);
  const effort = clamp(task.effort, 1, 10, 5);
  return (impact / effort) * goalWeight(goal) * abcdeWeight(task.abcde);
}

/** End of the local day `days` days after `now` (inclusive cutoff for "urgent"). */
export function urgentCutoff(now, urgentDays) {
  const d = new Date(now);
  d.setDate(d.getDate() + Number(urgentDays || 0));
  d.setHours(23, 59, 59, 999);
  return d;
}

export function isUrgent(task, now, urgentDays = 2) {
  if (!task.dueDate) return false;
  return new Date(task.dueDate).getTime() <= urgentCutoff(now, urgentDays).getTime();
}

export function isImportant(task) {
  return task.abcde === 'A' || task.abcde === 'B' || Number(task.impact) >= 7;
}

/** Suggested Eisenhower quadrant. D/E labels win over urgency/importance. */
export function suggestQuadrant(task, now, urgentDays = 2) {
  if (task.abcde === 'E') return 'Q4';
  if (task.abcde === 'D') return 'Q3';
  const u = isUrgent(task, now, urgentDays);
  const i = isImportant(task);
  if (u && i) return 'Q1';
  if (i) return 'Q2';
  if (u) return 'Q3';
  return 'Q4';
}

export function effectiveQuadrant(task, suggested) {
  return task.quadrant ?? suggested;
}

/** Number of tasks in the vital-few group: ceil(20% × n), min 1 (0 when n = 0). */
export function topCount(n) {
  if (n <= 0) return 0;
  return Math.max(1, Math.ceil(n * 0.2));
}

/**
 * Annotate tasks with computed fields.
 * @param {object[]} tasks plain task objects
 * @param {Map|object} goals map goalId -> goal
 * @param {{urgentDays?: number, now?: Date}} opts
 * @returns {object[]} new objects with value, top20, urgent, important, suggestedQuadrant, effectiveQuadrant
 */
export function annotateTasks(tasks, goals, { urgentDays = 2, now = new Date() } = {}) {
  const getGoal = (id) => (id == null ? null : goals instanceof Map ? goals.get(id) : goals[id]) ?? null;
  const out = tasks.map((t) => {
    const goal = getGoal(idOf(t.goal));
    const suggested = suggestQuadrant(t, now, urgentDays);
    return {
      ...t,
      value: round(taskValue(t, goal), 4),
      urgent: isUrgent(t, now, urgentDays),
      important: isImportant(t),
      suggestedQuadrant: suggested,
      effectiveQuadrant: effectiveQuadrant(t, suggested),
      top20: false,
    };
  });
  const topIds = new Set(top20(out).map((t) => idOf(t)));
  for (const t of out) t.top20 = topIds.has(idOf(t));
  return out;
}

/** Vital-few tasks among open top-level tasks, by value desc. Expects `value` (or computes with no goal). */
export function top20(tasks) {
  const pool = tasks.filter((t) => isOpen(t) && !t.parent);
  const sorted = [...pool].sort(byValueDesc);
  return sorted.slice(0, topCount(pool.length));
}

function byValueDesc(a, b) {
  return (b.value ?? taskValue(b)) - (a.value ?? taskValue(a));
}

/**
 * Frog suggestion: open A tasks ordered by abcde → rank → value.
 * Falls back to the highest-value vital-few task. Expects annotated tasks.
 */
export function suggestFrog(tasks) {
  const open = tasks.filter((t) => isOpen(t) && !t.parent);
  const aTasks = open.filter((t) => t.abcde === 'A');
  if (aTasks.length) return [...aTasks].sort(compareAbcde)[0];
  return top20(open)[0] ?? null;
}

/** Sort comparator: ABCDE letter, then rank (missing last), then value desc. */
export function compareAbcde(a, b) {
  const la = ABCDE.indexOf(a.abcde); const lb = ABCDE.indexOf(b.abcde);
  const ia = la === -1 ? 99 : la; const ib = lb === -1 ? 99 : lb;
  if (ia !== ib) return ia - ib;
  const ra = a.abcdeRank ?? Infinity; const rb = b.abcdeRank ?? Infinity;
  if (ra !== rb) return ra - rb;
  return byValueDesc(a, b);
}

/** Cumulative Pareto curve over open top-level tasks. */
export function paretoCurve(tasks) {
  const pool = tasks.filter((t) => isOpen(t) && !t.parent).sort(byValueDesc);
  const total = pool.reduce((s, t) => s + (t.value ?? 0), 0);
  const n = topCount(pool.length);
  let cum = 0;
  return pool.map((t, i) => {
    cum += t.value ?? 0;
    return {
      id: idOf(t),
      title: t.title,
      value: round(t.value ?? 0, 4),
      cumPct: total > 0 ? round((cum / total) * 100, 2) : 0,
      itemPct: round(((i + 1) / pool.length) * 100, 2),
      top: i < n,
    };
  });
}

/** Share (%) of total value held by the vital-few group. */
export function topValueShare(tasks) {
  const curve = paretoCurve(tasks);
  if (!curve.length) return 0;
  const n = topCount(curve.length);
  return curve[n - 1].cumPct;
}

function round(n, d) {
  const f = 10 ** d;
  return Math.round(n * f) / f;
}
