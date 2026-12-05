import mongoose from 'mongoose';

const HHMM = /^([01]\d|2[0-3]):[0-5]\d$/;
const YMD = /^\d{4}-\d{2}-\d{2}$/;

const TaskSchema = new mongoose.Schema({
  title: { type: String, required: true, trim: true },
  description: { type: String, default: '' },
  goal: { type: mongoose.Schema.Types.ObjectId, ref: 'Goal', default: null },
  keyArea: { type: String, default: '' },
  parent: { type: mongoose.Schema.Types.ObjectId, ref: 'Task', default: null },
  abcde: { type: String, enum: ['A', 'B', 'C', 'D', 'E', null], default: null },
  abcdeRank: { type: Number, min: 1, default: null },
  consequence: { type: String, default: '' },
  impact: { type: Number, min: 1, max: 10, default: 5 },
  effort: { type: Number, min: 1, max: 10, default: 5 },
  quadrant: { type: String, enum: ['Q1', 'Q2', 'Q3', 'Q4', null], default: null },
  dueDate: { type: Date, default: null },
  plannedDate: { type: String, match: YMD, default: null },
  timeBlock: {
    type: new mongoose.Schema({
      start: { type: String, match: HHMM, required: true },
      end: { type: String, match: HHMM, required: true },
    }, { _id: false }),
    default: null,
  },
  estimateMin: { type: Number, min: 0, default: null },
  status: { type: String, enum: ['todo', 'doing', 'ai_running', 'review', 'done', 'archived'], default: 'todo' },
  completedAt: { type: Date, default: null },
  frogDate: { type: String, match: YMD, default: null },
  order: { type: Number, default: 0 },
  tags: { type: [String], default: [] },
  pomodoros: { type: Number, min: 0, default: 0 },
  workdir: { type: String, default: '' },
  sample: { type: Boolean, default: false },
}, { timestamps: true });

TaskSchema.index({ status: 1, plannedDate: 1 });
TaskSchema.index({ frogDate: 1 });
TaskSchema.index({ parent: 1 });

export default mongoose.model('Task', TaskSchema);
