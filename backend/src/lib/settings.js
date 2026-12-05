import { Settings } from '../models/index.js';

/** Load (or lazily create) the singleton settings document as a plain object. */
export async function getSettings() {
  const doc = await Settings.findOneAndUpdate(
    { _id: 'singleton' },
    { $setOnInsert: { _id: 'singleton' } },
    { upsert: true, new: true, setDefaultsOnInsert: true },
  ).lean();
  return doc;
}
