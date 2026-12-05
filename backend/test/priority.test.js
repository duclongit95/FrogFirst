import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  taskValue, goalWeight, abcdeWeight, topCount, isUrgent, isImportant, suggestQuadrant,
  annotateTasks, suggestFrog, paretoCurve, topValueShare, urgentCutoff, top20, compareAbcde,
} from '../src/logic/priority.js';

const NOW = new Date(2026, 11, 5, 10, 0, 0); // 5 Dec 2026 10:00 local

test('goal and abcde weights', () => {
  assert.equal(goalWeight(null), 0.9);
  assert.equal(goalWeight({ priority: 1 }), 1.0);
  assert.equal(goalWeight({ priority: 2 }), 1.25);
  assert.equal(goalWeight({ priority: 3 }), 1.5);
  assert.equal(abcdeWeight('A'), 1.5);
  assert.equal(abcdeWeight('E'), 0.3);
  assert.equal(abcdeWeight(undefined), 1.0);
});

test('taskValue = impact/effort × goalWeight × abcdeWeight', () => {
  assert.equal(taskValue({ impact: 8, effort: 4, abcde: 'A' }, { priority: 3 }), 2 * 1.5 * 1.5);
  assert.ok(Math.abs(taskValue({ impact: 5, effort: 5, abcde: 'C' }, null) - 0.72) < 1e-9);
  // missing impact/effort default to 5; out-of-range values clamped
  assert.equal(taskValue({ abcde: 'A' }, { priority: 1 }), 1.5);
  assert.equal(taskValue({ impact: 50, effort: 0, abcde: 'A' }, { priority: 1 }), 10 * 1.5);
});

test('topCount: ceil 20%, min 1', () => {
  assert.equal(topCount(0), 0);
  assert.equal(topCount(1), 1);
  assert.equal(topCount(5), 1);
  assert.equal(topCount(6), 2);
  assert.equal(topCount(10), 2);
  assert.equal(topCount(11), 3);
});

test('urgent uses end of day today + urgentDays', () => {
  const cutoff = urgentCutoff(NOW, 2);
  assert.equal(cutoff.getDate(), 7);
  assert.equal(cutoff.getHours(), 23);
  assert.ok(isUrgent({ dueDate: new Date(2026, 11, 7, 23, 0) }, NOW, 2));
  assert.ok(!isUrgent({ dueDate: new Date(2026, 11, 8, 0, 0) }, NOW, 2));
  assert.ok(isUrgent({ dueDate: new Date(2026, 10, 1) }, NOW, 2), 'overdue counts as urgent');
  assert.ok(!isUrgent({}, NOW, 2));
});

test('important: A/B or impact >= 7', () => {
  assert.ok(isImportant({ abcde: 'A' }));
  assert.ok(isImportant({ abcde: 'B' }));
  assert.ok(isImportant({ abcde: 'C', impact: 7 }));
  assert.ok(!isImportant({ abcde: 'C', impact: 6 }));
});

test('suggestQuadrant rules', () => {
  const soon = new Date(2026, 11, 6);
  assert.equal(suggestQuadrant({ abcde: 'E', impact: 10, dueDate: soon }, NOW), 'Q4');
  assert.equal(suggestQuadrant({ abcde: 'D', impact: 10 }, NOW), 'Q3');
  assert.equal(suggestQuadrant({ abcde: 'A', dueDate: soon }, NOW), 'Q1');
  assert.equal(suggestQuadrant({ abcde: 'B' }, NOW), 'Q2');
  assert.equal(suggestQuadrant({ abcde: 'C', dueDate: soon }, NOW), 'Q3');
  assert.equal(suggestQuadrant({ abcde: 'C' }, NOW), 'Q4');
});

test('annotateTasks marks top20 among open top-level tasks only; quadrant override wins', () => {
  const goals = new Map([['g1', { _id: 'g1', priority: 3 }]]);
  const tasks = [
    { _id: 't1', status: 'todo', abcde: 'A', impact: 9, effort: 2, goal: 'g1' },
    { _id: 't2', status: 'todo', abcde: 'C', impact: 3, effort: 6 },
    { _id: 't3', status: 'done', abcde: 'A', impact: 10, effort: 1 },
    { _id: 't4', status: 'todo', abcde: 'A', impact: 10, effort: 1, parent: 't1' },
    { _id: 't5', status: 'doing', abcde: 'B', impact: 5, effort: 5, quadrant: 'Q1' },
  ];
  const out = annotateTasks(tasks, goals, { now: NOW });
  const by = Object.fromEntries(out.map((t) => [t._id, t]));
  assert.equal(by.t1.top20, true);
  assert.equal(by.t3.top20, false, 'done tasks excluded');
  assert.equal(by.t4.top20, false, 'sub-tasks excluded');
  assert.equal(out.filter((t) => t.top20).length, 1, 'ceil(0.2*3) = 1');
  assert.equal(by.t5.suggestedQuadrant, 'Q2');
  assert.equal(by.t5.effectiveQuadrant, 'Q1');
});

test('suggestFrog prefers A tasks by rank then value; falls back to top value', () => {
  const tasks = annotateTasks([
    { _id: 'a1', status: 'todo', abcde: 'A', abcdeRank: 2, impact: 10, effort: 1 },
    { _id: 'a2', status: 'todo', abcde: 'A', abcdeRank: 1, impact: 2, effort: 9 },
    { _id: 'b1', status: 'todo', abcde: 'B', impact: 10, effort: 1 },
  ], {}, { now: NOW });
  assert.equal(suggestFrog(tasks)._id, 'a2');
  const noA = annotateTasks([
    { _id: 'b1', status: 'todo', abcde: 'B', impact: 4, effort: 4 },
    { _id: 'c1', status: 'todo', abcde: 'C', impact: 10, effort: 1 },
  ], {}, { now: NOW });
  assert.equal(suggestFrog(noA)._id, 'c1');
  assert.equal(suggestFrog([]), null);
});

test('compareAbcde: letter, then rank (missing last), then value', () => {
  const list = [
    { id: 1, abcde: 'B', value: 9 },
    { id: 2, abcde: 'A', value: 1 },
    { id: 3, abcde: 'A', abcdeRank: 1, value: 0.5 },
    { id: 4, value: 99 },
  ].sort(compareAbcde);
  assert.deepEqual(list.map((t) => t.id), [3, 2, 1, 4]);
});

test('paretoCurve is cumulative and ends at 100%', () => {
  const tasks = [
    { _id: 'x', status: 'todo', value: 6 },
    { _id: 'y', status: 'todo', value: 3 },
    { _id: 'z', status: 'todo', value: 1 },
  ];
  const c = paretoCurve(tasks);
  assert.deepEqual(c.map((p) => p.cumPct), [60, 90, 100]);
  assert.deepEqual(c.map((p) => p.top), [true, false, false]);
  assert.equal(topValueShare(tasks), 60);
  assert.equal(top20(tasks)[0]._id, 'x');
  assert.deepEqual(paretoCurve([]), []);
  assert.equal(topValueShare([]), 0);
});
