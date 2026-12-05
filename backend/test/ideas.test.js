import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildIdeasPrompt, normalizeIdeas } from '../src/logic/ideas.js';

test('ideas prompt carries profile, goals, done tasks, avoid list, focus, count and language', () => {
  const p = buildIdeasPrompt({
    profile: 'Network engineer, 6h/week', keyAreas: ['Hạ tầng mạng'],
    goals: [{ title: 'Learn K8s', status: 'active', horizon: 'year' }, { title: 'MFA rollout', status: 'achieved' }, { title: 'Old', status: 'dropped' }],
    doneTitles: ['Write Graph script'], avoid: ['Zabbix templates shop'], focus: 'no ads', count: 12, language: 'en',
  });
  assert.match(p, /Suggest 10 concrete/, 'count clamped to 10');
  assert.match(p, /Network engineer, 6h\/week/);
  assert.match(p, /Learn K8s/);
  assert.match(p, /MFA rollout/);
  assert.doesNotMatch(p, /"Old"/);
  assert.match(p, /Write Graph script/);
  assert.match(p, /Zabbix templates shop/);
  assert.match(p, /no ads/);
  assert.match(p, /in English/);
  assert.match(p, /ONLY this JSON/);
});

test('normalizeIdeas clamps, defaults, drops duplicates / avoided / empty titles', () => {
  const out = normalizeIdeas({ ideas: [
    { title: 'M365 audit service', pitch: 'Audit SMB tenants', potential: 'HIGH', effort: 'x', hoursPerWeek: 500, firstSteps: ['List checks', { title: 'Build report' }, '', 7], risks: ['time', 3] },
    { title: 'm365 audit service' },
    { title: 'Zabbix templates shop' },
    { title: '' },
    { title: 'Homelab course', potential: 'low', effort: 'L', hoursPerWeek: '6' },
  ] }, { avoid: ['Zabbix Templates Shop'] });
  assert.equal(out.length, 2);
  assert.deepEqual(out[0], {
    title: 'M365 audit service', pitch: 'Audit SMB tenants', fit: '', revenueModel: '', potential: 'high', effort: 'm', hoursPerWeek: 60,
    timeToFirstRevenue: '', startupCost: '', anonymity: '', firstSteps: ['List checks', 'Build report'], risks: ['time'],
  });
  assert.equal(out[1].effort, 'l');
  assert.equal(out[1].hoursPerWeek, 6);
  assert.deepEqual(normalizeIdeas(null), []);
  assert.equal(normalizeIdeas([{ title: 'A' }, { title: 'B' }], { max: 1 }).length, 1, 'accepts a bare array and respects max');
});

test('constraints: computer-only, anonymous, capital (defaults on) and their opposites', () => {
  const on = buildIdeasPrompt({ constraints: { capital: 'up to 50 million VND' } });
  assert.match(on, /entirely on a computer/);
  assert.match(on, /must NOT reveal my identity/);
  assert.match(on, /legal, with proper registration and taxes/);
  assert.match(on, /invest extra capital: up to 50 million VND/);
  assert.match(on, /"anonymity"/);
  const off = buildIdeasPrompt({ constraints: { computerOnly: false, anonymous: false } });
  assert.doesNotMatch(off, /entirely on a computer/);
  assert.doesNotMatch(off, /must NOT reveal/);
  assert.match(off, /Prefer low-cost ideas/);
  assert.equal(normalizeIdeas([{ title: 'X', anonymity: 'Pseudonymous brand on Gumroad' }])[0].anonymity, 'Pseudonymous brand on Gumroad');
});
