// Runs a read-only "thinking" job (plan, ✨ assist, ideas, CLI check) through the bridge in plan mode
// (empty folder, no file edits) with Claude Code or Antigravity CLI.
import { bridge } from './bridge.js';
import { getSettings } from './settings.js';
import { badRequest } from './errors.js';

export const THINK_AGENTS = ['claude', 'agy'];
export const agentName = (id) => (id === 'agy' ? 'Antigravity' : 'Claude');

export function checkAgent(agent) {
  const a = agent || 'claude';
  if (!THINK_AGENTS.includes(a)) throw badRequest(`agent must be one of ${THINK_AGENTS.join(', ')}`);
  return a;
}

export async function startClaude(id, prompt, { model, agent = 'claude' } = {}) {
  const settings = await getSettings();
  const m = agent === 'claude' ? (model ?? settings.aiPlanModel ?? '') : '';
  return bridge('POST', '/runs', { id: String(id), agentId: agent, purpose: 'plan', prompt, model: m });
}

/** Poll a bridge run once. Returns the bridge payload (full output). */
export const pollClaude = (id) => bridge('GET', `/runs/${id}?since=0`, undefined, { timeoutMs: 8000 });

export const cancelClaude = (id) => bridge('POST', `/runs/${id}/cancel`, {}).catch(() => null);

/** Start and wait (used by the CLI check). */
export async function runClaudeAndWait(id, prompt, { timeoutMs = 120000, agent = 'claude' } = {}) {
  await startClaude(id, prompt, { agent });
  const t0 = Date.now();
  for (;;) {
    await new Promise((r) => setTimeout(r, 1000));
    const run = await pollClaude(id);
    if (['completed', 'failed', 'cancelled'].includes(run.status)) return run;
    if (Date.now() - t0 > timeoutMs) { await cancelClaude(id); return { ...run, status: 'failed', error: `Timed out after ${timeoutMs / 1000}s` }; }
  }
}
