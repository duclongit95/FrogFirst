// Runs Claude Code through the bridge in "plan" mode (read-only, empty folder) and waits for the answer.
import { bridge } from './bridge.js';
import { getSettings } from './settings.js';

export async function startClaude(id, prompt, { model } = {}) {
  const settings = await getSettings();
  return bridge('POST', '/runs', { id: String(id), agentId: 'claude', purpose: 'plan', prompt, model: model ?? settings.aiPlanModel ?? '' });
}

/** Poll a bridge run once. Returns the bridge payload (full output). */
export const pollClaude = (id) => bridge('GET', `/runs/${id}?since=0`, undefined, { timeoutMs: 8000 });

export const cancelClaude = (id) => bridge('POST', `/runs/${id}/cancel`, {}).catch(() => null);

/** Start and wait (used by the CLI check). */
export async function runClaudeAndWait(id, prompt, { timeoutMs = 120000 } = {}) {
  await startClaude(id, prompt);
  const t0 = Date.now();
  for (;;) {
    await new Promise((r) => setTimeout(r, 1000));
    const run = await pollClaude(id);
    if (['completed', 'failed', 'cancelled'].includes(run.status)) return run;
    if (Date.now() - t0 > timeoutMs) { await cancelClaude(id); return { ...run, status: 'failed', error: `Timed out after ${timeoutMs / 1000}s` }; }
  }
}
