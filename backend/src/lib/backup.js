// JSON backup / restore. Format: { app: "FrogFirst", version: 1, settings, goals, tasks, timelogs, runs }.
// Restore is lenient so backups from the Windows build import cleanly: ids may be `_id` or `id`,
// non-ObjectId ids are remapped, and invalid fields are dropped instead of failing the whole import.
import mongoose from 'mongoose';
import { Goal, Task, TimeLog, AgentRun, Settings, Idea, SETTINGS_FIELDS } from '../models/index.js';
import { pick } from './pick.js';
import { badRequest } from './errors.js';

const strip = ({ __v, ...rest }) => rest;

export async function exportBackup() {
  const [settings, goals, tasks, timelogs, runs, ideas] = await Promise.all([
    Settings.findById('singleton').lean(), Goal.find().lean(), Task.find().lean(), TimeLog.find().lean(), AgentRun.find().lean(), Idea.find().lean(),
  ]);
  return {
    app: 'FrogFirst', version: 1, exportedAt: new Date().toISOString(),
    settings: settings ? strip(settings) : {},
    goals: goals.map(strip), tasks: tasks.map(strip), timelogs: timelogs.map(strip), runs: runs.map(strip),
    ideas: ideas.map(strip), // extra key (optional on import)
  };
}

const { isValidObjectId } = mongoose;
const refOf = (v) => (v == null || v === '' ? null : String(typeof v === 'object' ? v._id ?? v.id ?? v.$oid ?? '' : v));

function makeIdMap(list) {
  const map = new Map();
  for (const doc of list) {
    const old = refOf(doc._id ?? doc.id);
    const id = old && isValidObjectId(old) && /^[a-f\d]{24}$/i.test(old) ? old : new mongoose.Types.ObjectId().toString();
    if (old) map.set(old, id);
    doc.__newId = id;
  }
  return map;
}

/** Build a valid document, dropping fields that fail validation. Returns null if still invalid. */
function sanitize(Model, raw) {
  const { __newId, id, _id, __v, ...data } = raw;
  for (let attempt = 0; attempt < 10; attempt++) {
    const doc = new Model({ ...data, _id: __newId });
    const err = doc.validateSync();
    if (!err) return { doc, dropped: attempt };
    for (const path of Object.keys(err.errors)) {
      if (Model.schema.path(path)?.isRequired && !path.includes('.')) return null;
      delete data[path.split('.')[0]]; // rebuild without the field so schema defaults apply
    }
  }
  return null;
}

export function prepareRestore(data) {
  if (!data || data.app !== 'FrogFirst') throw badRequest('Not a FrogFirst backup (missing app: "FrogFirst")', { code: 'invalid_backup' });
  if (Number(data.version) > 1) throw badRequest(`Unsupported backup version ${data.version}`, { code: 'invalid_backup' });

  const goals = structuredClone(data.goals || []);
  const tasks = structuredClone(data.tasks || []);
  const logs = structuredClone(data.timelogs || []);
  const runs = structuredClone(data.runs || data.agentruns || []);
  const ideas = Array.isArray(data.ideas) ? structuredClone(data.ideas) : null; // optional (absent in Windows backups)
  const goalMap = makeIdMap(goals);
  const taskMap = makeIdMap(tasks);
  makeIdMap(logs);
  makeIdMap(runs);
  if (ideas) makeIdMap(ideas);
  const remap = (map, v) => { const k = refOf(v); return k ? map.get(k) ?? null : null; };
  for (const t of tasks) { t.goal = remap(goalMap, t.goal); t.parent = remap(taskMap, t.parent); }
  for (const l of logs) l.task = remap(taskMap, l.task);
  for (const r of runs) r.task = remap(taskMap, r.task);
  for (const i of ideas || []) { i.goal = remap(goalMap, i.goal); i.batch = null; }

  const report = { goals: 0, tasks: 0, timelogs: 0, runs: 0, ideas: 0, skipped: 0, fieldsDropped: 0 };
  const build = (Model, list, key) => {
    const docs = [];
    for (const raw of list) {
      const res = sanitize(Model, raw);
      if (!res) { report.skipped++; continue; }
      report.fieldsDropped += res.dropped;
      docs.push(res.doc.toObject());
    }
    report[key] = docs.length;
    return docs;
  };
  const goalDocs = build(Goal, goals, 'goals');
  const taskDocs = build(Task, tasks, 'tasks');
  const logDocs = build(TimeLog, logs, 'timelogs');
  const runDocs = build(AgentRun, runs, 'runs');
  const ideaDocs = ideas ? build(Idea, ideas, 'ideas') : null;
  return { goalDocs, taskDocs, logDocs, runDocs, ideaDocs, report };
}

export async function restoreBackup(data) {
  const { goalDocs, taskDocs, logDocs, runDocs, ideaDocs, report } = prepareRestore(data);
  await Promise.all([Goal.deleteMany({}), Task.deleteMany({}), TimeLog.deleteMany({}), AgentRun.deleteMany({})]);
  await Goal.insertMany(goalDocs, { timestamps: false });
  await Task.insertMany(taskDocs, { timestamps: false });
  await TimeLog.insertMany(logDocs, { timestamps: false });
  await AgentRun.insertMany(runDocs, { timestamps: false });
  if (ideaDocs) { await Idea.deleteMany({}); await Idea.insertMany(ideaDocs, { timestamps: false }); }

  if (data.settings && typeof data.settings === 'object') {
    const s = pick(data.settings, SETTINGS_FIELDS);
    const probe = new Settings({ _id: 'singleton', ...s });
    const err = probe.validateSync();
    if (err) for (const p of Object.keys(err.errors)) delete s[p];
    await Settings.findOneAndUpdate({ _id: 'singleton' }, { $set: s }, { upsert: true, setDefaultsOnInsert: true });
  }
  return report;
}
