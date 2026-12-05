import { test } from 'node:test';
import assert from 'node:assert/strict';
import { prepareRestore } from '../src/lib/backup.js';

test('rejects non-FrogFirst payloads', () => {
  assert.throws(() => prepareRestore({ app: 'Other' }), /Not a FrogFirst backup/);
  assert.throws(() => prepareRestore({ app: 'FrogFirst', version: 2 }), /Unsupported/);
});

test('remaps legacy ids, keeps ObjectIds, drops invalid fields, skips docs missing required fields', () => {
  const oid = '65a1b2c3d4e5f60718293a4b';
  const { taskDocs, goalDocs, logDocs, report } = prepareRestore({
    app: 'FrogFirst', version: 1,
    goals: [{ id: 'goal-1', title: 'Net', priority: 3 }],
    tasks: [
      { _id: oid, title: 'Parent', goal: 'goal-1', abcde: 'A', status: 'todo' },
      { id: 'legacy-child', title: 'Child', parent: oid, status: 'weird-status', plannedDate: '2026-12-01' },
      { id: 'no-title' },
    ],
    timelogs: [{ id: 'l1', task: 'legacy-child', start: '2026-12-01T02:00:00Z', end: '2026-12-01T03:00:00Z' }],
  });
  assert.equal(goalDocs.length, 1);
  assert.equal(taskDocs.length, 2);
  assert.equal(report.skipped, 1);
  const [parent, child] = taskDocs;
  assert.equal(String(parent._id), oid, 'valid ObjectId kept');
  assert.equal(String(parent.goal), String(goalDocs[0]._id), 'goal ref remapped');
  assert.equal(String(child.parent), oid);
  assert.equal(child.status, 'todo', 'invalid enum dropped back to default');
  assert.equal(String(logDocs[0].task), String(child._id), 'timelog ref remapped');
  assert.ok(report.fieldsDropped >= 1);
});

test('optional ideas are restored with goal refs remapped; absent ideas are left alone', () => {
  const withIdeas = prepareRestore({ app: 'FrogFirst', version: 1, goals: [{ id: 'g', title: 'G' }], ideas: [{ id: 'i1', title: 'Idea', goal: 'g', status: 'converted' }] });
  assert.equal(withIdeas.ideaDocs.length, 1);
  assert.equal(String(withIdeas.ideaDocs[0].goal), String(withIdeas.goalDocs[0]._id));
  assert.equal(prepareRestore({ app: 'FrogFirst', version: 1 }).ideaDocs, null, 'Windows backups without ideas do not wipe ideas');
});
