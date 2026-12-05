// 💡 Money-making project ideas: generate with Claude (plan mode, read-only), sync, convert to a goal.
import mongoose from 'mongoose';
import { Goal, Idea, IdeaRun, Settings, Task } from '../models/index.js';
import { getSettings } from './settings.js';
import { startClaude, pollClaude, cancelClaude } from './claude.js';
import { buildIdeasPrompt, normalizeIdeas } from '../logic/ideas.js';
import { extractJson } from '../logic/aiplan.js';
import { AppError, badRequest } from './errors.js';

const GRACE_MS = 15000;
const STALE_MS = 65 * 60_000;

export async function startIdeas({ focus = '', count = 5, agent = 'claude' } = {}) {
  if (await IdeaRun.exists({ status: 'generating' })) throw new AppError(409, 'ideas_running', 'Claude is already looking for ideas');
  const settings = await getSettings();
  const since = new Date(Date.now() - 60 * 24 * 3600_000);
  const [goals, done, previous] = await Promise.all([
    Goal.find({ status: { $in: ['active', 'achieved'] } }, 'title status horizon').lean(),
    Task.find({ status: 'done', parent: null, completedAt: { $gte: since } }, 'title').sort({ completedAt: -1 }).limit(60).lean(),
    Idea.find({}, 'title').sort({ createdAt: -1 }).limit(80).lean(),
  ]);
  const avoid = previous.map((i) => i.title);
  const prompt = buildIdeasPrompt({
    profile: settings.ideaProfile, keyAreas: settings.keyAreas, goals, doneTitles: done.map((t) => t.title),
    avoid, focus, count, language: settings.language,
    constraints: { computerOnly: settings.ideaComputerOnly !== false, anonymous: settings.ideaAnonymous !== false, capital: settings.ideaCapital },
  });
  const id = new mongoose.Types.ObjectId();
  const run = await IdeaRun.create({ _id: id, focus, count, agent, avoid, bridgeRunId: String(id), startedAt: new Date() });
  try {
    await startClaude(id, prompt, { model: settings.aiPlanModel, agent });
  } catch (err) {
    run.status = 'failed'; run.error = err.message; run.finishedAt = new Date();
    await run.save();
  }
  return run;
}

export async function syncIdeaRun(run) {
  if (run.status !== 'generating') return run;
  let r;
  try {
    r = await pollClaude(run.bridgeRunId);
  } catch (err) {
    const age = Date.now() - new Date(run.startedAt || run.createdAt).getTime();
    if (err.status === 404 && age < GRACE_MS) return run;
    if (err.code === 'bridge_offline' && age < STALE_MS) return run;
    run.status = 'failed';
    run.error = err.status === 404 ? 'The bridge lost this run (it was probably restarted). Try again.' : err.message;
    run.finishedAt = new Date();
    await run.save();
    return run;
  }
  if (!['completed', 'failed', 'cancelled'].includes(r.status)) return run;
  run.raw = (r.output || '').slice(-100 * 1024);
  run.finishedAt = new Date();
  if (r.status === 'completed') {
    try {
      const ideas = normalizeIdeas(extractJson(run.raw), { max: run.count || 10, avoid: run.avoid });
      if (!ideas.length) throw new Error('no usable ideas in the answer');
      await Idea.insertMany(ideas.map((i) => ({ ...i, batch: run._id, agent: run.agent })));
      run.ideas = ideas.length;
      run.status = 'ready';
    } catch (err) {
      run.status = 'failed';
      run.error = `Could not read the AI's ideas: ${err.message}`;
    }
  } else {
    run.status = r.status === 'cancelled' ? 'cancelled' : 'failed';
    run.error = r.error || 'AI run failed';
    run.hint = r.hint || '';
  }
  await run.save();
  return run;
}

export async function cancelIdeaRun(run) {
  if (run.status === 'generating') {
    await cancelClaude(run.bridgeRunId);
    run.status = 'cancelled'; run.error = 'Cancelled by user'; run.finishedAt = new Date();
    await run.save();
  }
  return run;
}

/** Turn an idea into a goal (quarter, priority 2) with one task per first step. */
export async function convertIdea(idea) {
  if (idea.status === 'converted' && idea.goal) throw badRequest('This idea is already a goal');
  const s = await getSettings();
  const keyArea = s.ideaKeyArea || 'Kiếm thêm thu nhập';
  if (!(s.keyAreas || []).includes(keyArea)) await Settings.updateOne({ _id: 'singleton' }, { $push: { keyAreas: keyArea } });
  const description = [idea.pitch, idea.revenueModel && `💰 ${idea.revenueModel}`, idea.timeToFirstRevenue && `⏱ ${idea.timeToFirstRevenue}`,
    idea.startupCost && `💵 ${idea.startupCost}`, idea.anonymity && `🕶 ${idea.anonymity}`, idea.risks?.length && `⚠ ${idea.risks.join('; ')}`].filter(Boolean).join('\n');
  const goal = await Goal.create({ title: idea.title, description, horizon: 'quarter', keyArea, priority: 2, color: '#F59E0B' });
  const tasks = await Task.insertMany((idea.firstSteps || []).map((title, i) => ({
    title, goal: goal._id, keyArea, abcde: 'B', abcdeRank: i + 1, estimateMin: (s.pomodoroWork || 25) * 2, order: i,
  })));
  idea.status = 'converted';
  idea.goal = goal._id;
  await idea.save();
  return { goal, tasks: tasks.length };
}

let timer = null;
export function startIdeaSync(ms = 30000) {
  if (timer) return;
  timer = setInterval(async () => {
    try { for (const run of await IdeaRun.find({ status: 'generating' })) await syncIdeaRun(run); } catch (err) { console.error('[ideas] sync failed', err.message); }
  }, ms);
  timer.unref?.();
}
