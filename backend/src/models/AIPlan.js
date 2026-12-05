import mongoose from 'mongoose';

const AIPlanSchema = new mongoose.Schema({
  date: { type: String, required: true, match: /^\d{4}-\d{2}-\d{2}$/ },
  version: { type: Number, default: 1 },
  status: { type: String, enum: ['generating', 'ready', 'failed', 'accepted', 'superseded', 'cancelled'], default: 'generating' },
  trigger: { type: String, enum: ['manual', 'auto', 'regenerate'], default: 'manual' },
  agent: { type: String, enum: ['claude', 'agy'], default: 'claude' },
  feedback: { type: String, default: '' },
  note: { type: String, default: '' },
  basedOn: { type: mongoose.Schema.Types.ObjectId, ref: 'AIPlan', default: null },
  keys: { type: mongoose.Schema.Types.Mixed, default: null }, // { taskById, goalById, taskKeyById, goalKeyById }
  hint: { type: String, default: '' },
  bridgeRunId: { type: String, default: null },
  prompt: { type: String, default: '' },
  raw: { type: String, default: '' },
  plan: { type: mongoose.Schema.Types.Mixed, default: null },
  error: { type: String, default: '' },
  startedAt: { type: Date, default: null },
  finishedAt: { type: Date, default: null },
  acceptedAt: { type: Date, default: null },
}, { timestamps: true });

AIPlanSchema.index({ date: 1, version: -1 });

export default mongoose.model('AIPlan', AIPlanSchema);
