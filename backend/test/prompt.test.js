import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildDelegatePrompt } from '../src/logic/prompt.js';

test('delegate prompt includes context, open steps, rules and language', () => {
  const p = buildDelegatePrompt({
    task: { title: 'Write offboarding script', description: 'Use Graph', consequence: 'Leavers keep access', dueDate: '2026-12-09T10:00:00Z', abcde: 'A', keyArea: 'M365' },
    goal: { title: 'Automate M365' },
    steps: [{ title: 'Register app', status: 'done' }, { title: 'Revoke licences', status: 'todo' }],
    note: 'Use PowerShell 7', language: 'vi', allowWrite: false, workdir: '/Users/x/proj',
  });
  assert.match(p, /# Task: Write offboarding script/);
  assert.match(p, /Goal: Automate M365/);
  assert.match(p, /Key result area: M365/);
  assert.match(p, /Due: 2026-12-09/);
  assert.match(p, /Consequence if not done: Leavers keep access/);
  assert.match(p, /1\. Revoke licences/);
  assert.doesNotMatch(p, /Register app/, 'done steps omitted');
  assert.match(p, /Use PowerShell 7/);
  assert.match(p, /Read-only/);
  assert.match(p, /\/Users\/x\/proj/);
  assert.match(p, /Never run destructive commands/);
  assert.match(p, /Reply in Vietnamese/);
});

test('write mode and English', () => {
  const p = buildDelegatePrompt({ task: { title: 'X' }, allowWrite: true, language: 'en' });
  assert.match(p, /may create and edit files/);
  assert.match(p, /Reply in English/);
});
