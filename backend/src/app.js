import express from 'express';
import mongoose from 'mongoose';
import { errorMiddleware, notFoundMiddleware } from './lib/errors.js';
import settingsRoutes from './routes/settings.js';
import goalRoutes from './routes/goals.js';
import taskRoutes from './routes/tasks.js';
import timerRoutes from './routes/timer.js';
import statsRoutes from './routes/stats.js';
import dataRoutes from './routes/data.js';
import pomodoroRoutes from './routes/pomodoro.js';
import aiRoutes from './routes/ai.js';
import aiPlanRoutes from './routes/aiplan.js';
import ideaRoutes from './routes/ideas.js';

export function createApp() {
  const app = express();
  app.disable('x-powered-by');
  app.use(express.json({ limit: '20mb' }));

  app.get('/api/health', (_req, res) => {
    res.json({ ok: true, db: mongoose.connection.readyState === 1, time: new Date().toISOString(), tz: process.env.TZ || null });
  });
  app.use('/api/settings', settingsRoutes);
  app.use('/api/goals', goalRoutes);
  app.use('/api/tasks', taskRoutes);
  app.use('/api', timerRoutes);
  app.use('/api/stats', statsRoutes);
  app.use('/api/data', dataRoutes);
  app.use('/api/pomodoro', pomodoroRoutes);
  app.use('/api', aiRoutes);
  app.use('/api', aiPlanRoutes);
  app.use('/api/ideas', ideaRoutes);

  app.use('/api', notFoundMiddleware);
  app.use(errorMiddleware);
  return app;
}
