import mongoose from 'mongoose';

const TimeLogSchema = new mongoose.Schema({
  task: { type: mongoose.Schema.Types.ObjectId, ref: 'Task', default: null },
  start: { type: Date, required: true },
  end: { type: Date, default: null },
  kind: { type: String, enum: ['free', 'focus', 'pomodoro'], default: 'free' },
  pomodoroCompleted: { type: Boolean, default: false },
  interruptions: { type: Number, min: 0, default: 0 },
  note: { type: String, default: '' },
}, { timestamps: true });

TimeLogSchema.index({ start: 1 });
TimeLogSchema.index({ task: 1 });

export default mongoose.model('TimeLog', TimeLogSchema);
