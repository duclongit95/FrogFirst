import mongoose from 'mongoose';
import { createApp } from './app.js';
import { startTicker } from './lib/pomodoro.js';
import { startRunSync } from './lib/runs.js';
import { startPlanScheduler } from './lib/aiplan.js';
import { startIdeaSync } from './lib/ideas.js';

const PORT = Number(process.env.PORT || 4000);
const MONGO_URL = process.env.MONGO_URL || 'mongodb://127.0.0.1:27017/frogfirst';

async function main() {
  mongoose.set('strictQuery', true);
  await mongoose.connect(MONGO_URL, { serverSelectionTimeoutMS: 15000 });
  console.log(`[db] connected ${MONGO_URL.replace(/\/\/[^@]*@/, '//***@')}`);
  startTicker(15000);
  startRunSync(5000);
  startPlanScheduler(30000);
  startIdeaSync(30000);
  const server = createApp().listen(PORT, () => console.log(`[api] listening on :${PORT} (TZ=${process.env.TZ})`));

  const shutdown = async (sig) => {
    console.log(`[api] ${sig} - shutting down`);
    server.close();
    await mongoose.disconnect().catch(() => {});
    process.exit(0);
  };
  process.on('SIGTERM', () => shutdown('SIGTERM'));
  process.on('SIGINT', () => shutdown('SIGINT'));
}

main().catch((err) => {
  console.error('[fatal]', err);
  process.exit(1);
});
