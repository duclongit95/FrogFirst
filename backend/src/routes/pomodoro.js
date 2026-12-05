import { Router } from 'express';
import { Task } from '../models/index.js';
import { ah } from '../lib/errors.js';
import { tick, act, todayStats } from '../lib/pomodoro.js';
import { getSettings } from '../lib/settings.js';
import { pomodoroConfig } from '../logic/pomodoro.js';

const r = Router();

async function payload(state) {
  const [settings, today, task] = await Promise.all([
    getSettings(), todayStats(), state.task ? Task.findById(state.task, 'title abcde abcdeRank pomodoros status').lean() : null,
  ]);
  return { state: { ...state, task: task || null }, config: pomodoroConfig(settings), sound: settings.pomodoroSound !== false, today, now: new Date().toISOString() };
}

r.get('/', ah(async (_req, res) => res.json(await payload(await tick()))));
r.post('/:action', ah(async (req, res) => res.json(await payload(await act(req.params.action, { task: req.body?.task || null })))));

export default r;
