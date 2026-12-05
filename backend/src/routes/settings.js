import { Router } from 'express';
import { Settings, SETTINGS_FIELDS } from '../models/index.js';
import { ah } from '../lib/errors.js';
import { getSettings } from '../lib/settings.js';
import { pick } from '../lib/pick.js';

const r = Router();

r.get('/', ah(async (_req, res) => res.json(await getSettings())));

r.patch('/', ah(async (req, res) => {
  await getSettings();
  const update = pick(req.body, SETTINGS_FIELDS);
  const doc = await Settings.findByIdAndUpdate('singleton', { $set: update }, { new: true, runValidators: true }).lean();
  res.json(doc);
}));

export default r;
