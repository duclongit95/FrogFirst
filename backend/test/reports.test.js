import { test } from 'node:test';
import assert from 'node:assert/strict';
import { weekReport, logMinutes, valueByGoal } from '../src/logic/reports.js';

const at = (d, h, m = 0) => new Date(2026, 11, d, h, m);

test('logMinutes handles open logs and never goes negative', () => {
  assert.equal(logMinutes({ start: at(1, 9), end: at(1, 10) }), 60);
  assert.equal(logMinutes({ start: at(1, 9) }, at(1, 9, 30)), 30);
  assert.equal(logMinutes({ start: at(1, 10), end: at(1, 9) }), 0);
});

test('weekReport aggregates time, frogs, pomodoros, accuracy', () => {
  const tasks = [
    { _id: 'a', status: 'done', top20: true, abcde: 'A', effectiveQuadrant: 'Q2', completedAt: at(1, 12), estimateMin: 60, frogDate: '2026-11-30' },
    { _id: 'a1', status: 'todo', parent: 'a', abcde: 'B', effectiveQuadrant: 'Q4' },
    { _id: 'b', status: 'todo', top20: false, abcde: 'C', effectiveQuadrant: 'Q4', frogDate: '2026-12-01' },
  ];
  const logs = [
    { task: 'a', start: at(1, 9), end: at(1, 10), kind: 'pomodoro', pomodoroCompleted: true, interruptions: 2 },
    { task: 'a1', start: at(2, 9), end: at(2, 9, 30), kind: 'free' }, // sub-task -> counted for parent
    { task: 'b', start: at(2, 14), end: at(2, 14, 30), kind: 'free' },
    { task: 'b', start: at(8, 9), end: at(8, 10), kind: 'free' }, // next week, ignored
  ];
  const r = weekReport({ weekStart: '2026-11-30', logs, tasks });
  assert.equal(r.totalMinutes, 120);
  assert.equal(r.topMinutes, 90);
  assert.equal(r.topPct, 75);
  assert.equal(r.daily[1].top20, 60); // Tue 1 Dec
  assert.equal(r.daily[2].top20, 30);
  assert.equal(r.daily[2].other, 30);
  assert.equal(r.byAbcde.A, 90);
  assert.equal(r.byAbcde.C, 30);
  assert.equal(r.byQuadrant.Q2, 90);
  assert.equal(r.pomodoros, 1);
  assert.equal(r.interruptions, 2);
  assert.equal(r.frogsSet, 2);
  assert.equal(r.frogsEaten, 1);
  assert.equal(r.doneCount, 1);
  assert.equal(r.estimateAccuracy, 100); // 60 actual (log on 'a' only) vs 60 estimate
});

test('valueByGoal sums open top-level values per goal', () => {
  const out = valueByGoal([
    { goal: 'g1', status: 'todo', value: 2 },
    { goal: 'g1', status: 'done', value: 9 },
    { goal: null, status: 'todo', value: 1 },
    { goal: 'g1', status: 'todo', value: 5, parent: 'x' },
  ], [{ _id: 'g1', title: 'Net', color: '#000' }]);
  assert.deepEqual(out, [{ goal: 'g1', title: 'Net', color: '#000', value: 2 }, { goal: null, title: null, color: null, value: 1 }]);
});
