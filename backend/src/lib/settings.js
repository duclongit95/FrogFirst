import { Settings } from '../models/index.js';

/** Load (or lazily create) the singleton settings as a plain object, with schema defaults for fields added later. */
export async function getSettings() {
  const doc = await Settings.findOneAndUpdate(
    { _id: 'singleton' },
    { $setOnInsert: { _id: 'singleton' } },
    { upsert: true, new: true, setDefaultsOnInsert: true },
  ).lean();
  const defaults = new Settings({ _id: 'singleton' }).toObject();
  return { ...defaults, ...Object.fromEntries(Object.entries(doc).filter(([, v]) => v !== undefined)) };
}
