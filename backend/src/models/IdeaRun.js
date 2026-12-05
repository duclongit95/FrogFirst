import mongoose from 'mongoose';

// One Claude request for ideas. The bridge run id is this document's id (created before the call).
const IdeaRunSchema = new mongoose.Schema({
  status: { type: String, enum: ['generating', 'ready', 'failed', 'cancelled'], default: 'generating' },
  focus: { type: String, default: '' },
  agent: { type: String, enum: ['claude', 'agy'], default: 'claude' },
  count: { type: Number, default: 5 },
  avoid: { type: [String], default: [] },
  bridgeRunId: { type: String, default: null },
  raw: { type: String, default: '' },
  error: { type: String, default: '' },
  hint: { type: String, default: '' },
  ideas: { type: Number, default: 0 },
  startedAt: { type: Date, default: null },
  finishedAt: { type: Date, default: null },
}, { timestamps: true });

export default mongoose.model('IdeaRun', IdeaRunSchema);
