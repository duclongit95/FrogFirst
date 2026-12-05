import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildPlanContext, buildPlanPrompt, extractJson, normalizePlan, normHm, planToKeys, normalizeAssist, buildAssistPrompt } from '../src/logic/aiplan.js';

const settings = { workdayStart: '08:30', aiPlanCapacityMin: 360, pomodoroWork: 25 };
const tasks = [
  { _id: 'c', title: 'C task', abcde: 'C', status: 'todo', value: 1 },
  { _id: 'a2', title: 'A two', abcde: 'A', abcdeRank: 2, status: 'todo', value: 2, goal: 'g1' },
  { _id: 'od', title: 'Overdue B', abcde: 'B', status: 'todo', dueDate: '2026-12-01T10:00:00Z', value: 1 },
  { _id: 'a1', title: 'A one', abcde: 'A', abcdeRank: 1, status: 'doing', value: 3, estimateMin: 90 },
  { _id: 'done', title: 'Done', abcde: 'A', status: 'done' },
  { _id: 'sub', title: 'Sub', parent: 'a1', status: 'todo' },
];
const goals = [{ _id: 'g1', title: 'Net', status: 'active', priority: 3, horizon: 'quarter' }, { _id: 'g2', title: 'Old', status: 'achieved' }];

test('context: open top-level only, overdue first then ABCDE, short keys', () => {
  const ctx = buildPlanContext({ date: '2026-12-06', tasks, goals, settings, note: 'busy afternoon' });
  assert.deepEqual(ctx.payload.tasks.map((t) => t.title), ['Overdue B', 'A one', 'A two', 'C task']);
  assert.deepEqual(ctx.payload.tasks.map((t) => t.key), ['T1', 'T2', 'T3', 'T4']);
  assert.equal(ctx.taskById.T2, 'a1');
  assert.equal(ctx.payload.tasks[0].overdue, true);
  assert.equal(ctx.payload.tasks[1].subtasks, 1);
  assert.equal(ctx.payload.tasks[2].goal, 'G1');
  assert.equal(ctx.payload.goals.length, 1, 'only active goals');
  assert.equal(ctx.payload.note, 'busy afternoon');
  const json = JSON.stringify(ctx.payload);
  assert.ok(!json.includes('"a1"') && !json.includes('g1'), 'database ids never leak into the prompt');
});

test('context caps at 80 tasks', () => {
  const many = Array.from({ length: 120 }, (_, i) => ({ _id: `t${i}`, title: `T${i}`, status: 'todo', abcde: 'C' }));
  assert.equal(buildPlanContext({ date: '2026-12-06', tasks: many, goals: [], settings }).payload.tasks.length, 80);
});

test('prompt contains rules, schema, data, language, and previous plan + feedback when regenerating', () => {
  const ctx = buildPlanContext({ date: '2026-12-06', tasks, goals, settings });
  const p = buildPlanPrompt({ payload: ctx.payload, language: 'vi' });
  assert.match(p, /Eat That Frog/);
  assert.match(p, /ONLY one JSON object/);
  assert.match(p, /"schedule"/);
  assert.match(p, /in Vietnamese/);
  assert.doesNotMatch(p, /SUBSTANTIALLY DIFFERENT/);
  const p2 = buildPlanPrompt({ payload: ctx.payload, language: 'en', feedback: 'less meetings', previousPlan: { frog: { task: 'T2' } } });
  assert.match(p2, /SUBSTANTIALLY DIFFERENT/);
  assert.match(p2, /My feedback: less meetings/);
  assert.match(p2, /in English/);
});

test('extractJson prefers fenced json, falls back to braces, throws clearly', () => {
  assert.deepEqual(extractJson('Here:\n```json\n{"a":1}\n```\nbye {"b":2}'), { a: 1 });
  assert.deepEqual(extractJson('noise {"a":{"b":2}} trailing'), { a: { b: 2 } });
  assert.throws(() => extractJson('no json here'), /No JSON object/);
  assert.throws(() => extractJson('{ broken: }'), /Invalid JSON/);
});

test('normHm', () => {
  assert.equal(normHm('9:5'), '09:05');
  assert.equal(normHm('08:30:00'), '08:30');
  assert.equal(normHm('24:00'), null);
  assert.equal(normHm('abc'), null);
});

test('normalizePlan maps keys, drops unknowns, validates times, adds the frog, totals minutes', () => {
  const ctx = buildPlanContext({ date: '2026-12-06', tasks, goals, settings });
  const taskMap = new Map(tasks.map((t) => [t._id, t]));
  const plan = normalizePlan({
    summary: 'Good day', frog: { task: 't2', reason: 'biggest impact' },
    schedule: [
      { task: 'T3', start: '10:30', end: '11:30', pomodoros: 2, abcde: 'a', rank: 2, reason: 'x' },
      { task: 'T99', start: '12:00', end: '13:00' },
      { task: 'T3', start: '14:00', end: '15:00' },
      { task: 'T1', start: '9:00', end: '8:00' },
      { task: 'T4', start: 'soon' },
    ],
    delegate: [{ task: 'T4', agent: 'CODEX', reason: 'routine' }, { task: 'T4', agent: 'x' }, { task: 'T42' }],
    defer: [{ task: 'T1', reason: 'later' }], eliminate: [],
    goals: [{ goal: 'G1', status: 'at_risk', comment: 'slow' }, { goal: 'G9' }, { goal: 'G1', status: 'weird' }],
    newTasks: [{ title: 'Call vendor', goal: 'G1', abcde: 'z', estimateMin: 9999 }, { title: '' }],
    risks: ['r1', 5, ''], tips: 'not an array',
  }, { ...ctx, tasks: taskMap, workdayStart: '08:30', pomodoroWork: 25 });

  assert.equal(plan.frog.task, 'a1');
  assert.deepEqual(plan.schedule.map((s) => [s.task, s.start, s.end]), [['a1', '08:30', '10:00'], ['od', '09:00', '09:50'], ['a2', '10:30', '11:30']]);
  assert.equal(plan.schedule[0].autoAdded, true);
  assert.equal(plan.schedule[2].abcde, 'A');
  assert.deepEqual(plan.schedule.map((s) => s.order), [0, 1, 2]);
  assert.equal(plan.totalMinutes, 90 + 50 + 60);
  assert.deepEqual(plan.delegate, [{ task: 'c', reason: 'routine', agent: 'codex' }]);
  assert.equal(plan.goals.length, 1);
  assert.equal(plan.goals[0].goal, 'g1');
  assert.deepEqual(plan.newTasks, [{ title: 'Call vendor', goal: 'g1', abcde: 'B', estimateMin: 480, reason: '' }]);
  assert.deepEqual(plan.risks, ['r1']);
  assert.deepEqual(plan.tips, []);
  assert.equal(plan.tasks.a1.title, 'A one');

  const keyed = planToKeys(plan, ctx.taskKeyById, ctx.goalKeyById);
  assert.equal(keyed.frog.task, 'T2');
  assert.equal(keyed.schedule[0].task, 'T2');
});

test('normalizePlan tolerates garbage', () => {
  const p = normalizePlan(null, { taskById: {}, goalById: {}, tasks: new Map() });
  assert.equal(p.frog, null);
  assert.deepEqual(p.schedule, []);
  assert.equal(p.totalMinutes, 0);
});

test('assist prompt and normalisation clamp values', () => {
  const p = buildAssistPrompt({ task: { title: 'Fix VPN', impact: 5, effort: 5 }, steps: [{ title: 'Check logs' }], settings: { pomodoroWork: 25 }, language: 'en' });
  assert.match(p, /3–8 concrete next actions/);
  assert.match(p, /Check logs/);
  assert.match(p, /in English/);
  const n = normalizeAssist({ abcde: 'b', impact: 15, effort: 0, estimateMin: '90', consequence: 'Users stuck', steps: ['Check config', { title: 'Restart service' }, '', 7], reasoning: 'r' });
  assert.deepEqual(n, { abcde: 'B', impact: 10, effort: 1, estimateMin: 90, consequence: 'Users stuck', steps: ['Check config', 'Restart service'], reasoning: 'r' });
  assert.equal(normalizeAssist({ abcde: 'Z' }).abcde, null);
});
