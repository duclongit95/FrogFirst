import mongoose from 'mongoose';

// Singleton document (_id: 'singleton') holding the server-side pomodoro state.
const PomodoroSchema = new mongoose.Schema({
  _id: { type: String, default: 'singleton' },
  phase: { type: String, enum: ['idle', 'work', 'short_break', 'long_break'], default: 'idle' },
  running: { type: Boolean, default: false },
  task: { type: mongoose.Schema.Types.ObjectId, ref: 'Task', default: null },
  startedAt: { type: Date, default: null },
  endsAt: { type: Date, default: null },
  remainingSec: { type: Number, default: 0 },
  cycle: { type: Number, default: 0 },
  timeLog: { type: mongoose.Schema.Types.ObjectId, ref: 'TimeLog', default: null },
  interruptions: { type: Number, default: 0 },
  lastEvent: { type: String, default: null },
  lastEventAt: { type: Date, default: null },
}, { timestamps: true });

export default mongoose.model('Pomodoro', PomodoroSchema);
