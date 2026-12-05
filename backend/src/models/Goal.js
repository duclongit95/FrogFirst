import mongoose from 'mongoose';

const GoalSchema = new mongoose.Schema({
  title: { type: String, required: true, trim: true },
  description: { type: String, default: '' },
  horizon: { type: String, enum: ['year', 'quarter', 'month', 'week'], default: 'quarter' },
  keyArea: { type: String, default: '' },
  priority: { type: Number, min: 1, max: 3, default: 2 },
  deadline: { type: Date, default: null },
  color: { type: String, default: '#3FA34D' },
  status: { type: String, enum: ['active', 'achieved', 'dropped'], default: 'active' },
  sample: { type: Boolean, default: false },
}, { timestamps: true });

export default mongoose.model('Goal', GoalSchema);
