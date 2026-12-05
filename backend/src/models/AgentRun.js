import mongoose from 'mongoose';

const AgentRunSchema = new mongoose.Schema({
  task: { type: mongoose.Schema.Types.ObjectId, ref: 'Task', default: null },
  agentId: { type: String, required: true },
  agentName: { type: String, default: '' },
  mode: { type: String, enum: ['auto', 'handoff'], default: 'auto' },
  allowWrite: { type: Boolean, default: false },
  workdir: { type: String, default: '' },
  prompt: { type: String, default: '' },
  bridgeRunId: { type: String, default: null },
  status: { type: String, enum: ['queued', 'running', 'handoff', 'completed', 'failed', 'cancelled'], default: 'queued' },
  output: { type: String, default: '' },
  outputOffset: { type: Number, default: 0 },
  hint: { type: String, default: '' },
  error: { type: String, default: '' },
  startedAt: { type: Date, default: null },
  endedAt: { type: Date, default: null },
}, { timestamps: true });

AgentRunSchema.index({ task: 1, createdAt: -1 });
AgentRunSchema.index({ status: 1 });

export default mongoose.model('AgentRun', AgentRunSchema);
