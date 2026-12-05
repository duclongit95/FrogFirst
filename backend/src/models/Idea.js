import mongoose from 'mongoose';

// A money-making project idea suggested by Claude.
const IdeaSchema = new mongoose.Schema({
  title: { type: String, required: true, trim: true },
  pitch: { type: String, default: '' },
  fit: { type: String, default: '' },
  revenueModel: { type: String, default: '' },
  potential: { type: String, enum: ['low', 'medium', 'high'], default: 'medium' },
  effort: { type: String, enum: ['s', 'm', 'l'], default: 'm' },
  hoursPerWeek: { type: Number, default: null },
  timeToFirstRevenue: { type: String, default: '' },
  startupCost: { type: String, default: '' },
  anonymity: { type: String, default: '' },
  firstSteps: { type: [String], default: [] },
  risks: { type: [String], default: [] },
  status: { type: String, enum: ['new', 'saved', 'dismissed', 'converted'], default: 'new' },
  goal: { type: mongoose.Schema.Types.ObjectId, ref: 'Goal', default: null },
  batch: { type: mongoose.Schema.Types.ObjectId, ref: 'IdeaRun', default: null },
  agent: { type: String, default: 'claude' },
}, { timestamps: true });

IdeaSchema.index({ status: 1, createdAt: -1 });

export default mongoose.model('Idea', IdeaSchema);
