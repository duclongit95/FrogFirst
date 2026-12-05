import { Router } from 'express';
import { ah } from '../lib/errors.js';
import { createSample, deleteSample, sampleCounts } from '../lib/sample.js';
import { exportBackup, restoreBackup } from '../lib/backup.js';
import { ymd } from '../lib/dates.js';

const r = Router();

r.get('/sample', ah(async (_req, res) => res.json(await sampleCounts())));
r.post('/sample', ah(async (_req, res) => res.status(201).json(await createSample())));
r.delete('/sample', ah(async (_req, res) => res.json(await deleteSample())));

r.get('/backup', ah(async (_req, res) => {
  const data = await exportBackup();
  res.setHeader('Content-Disposition', `attachment; filename="frogfirst-backup-${ymd()}.json"`);
  res.json(data);
}));
r.post('/backup/restore', ah(async (req, res) => res.json({ ok: true, ...(await restoreBackup(req.body)) })));

export default r;
