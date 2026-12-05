import mongoose from 'mongoose';

const HHMM = /^([01]\d|2[0-3]):[0-5]\d$/;

// Singleton document (_id: 'singleton').
const SettingsSchema = new mongoose.Schema({
  _id: { type: String, default: 'singleton' },
  language: { type: String, enum: ['vi', 'en'], default: 'vi' },
  urgentDays: { type: Number, min: 0, max: 30, default: 2 },
  focusMinutes: { type: Number, min: 5, max: 240, default: 90 },
  keyAreas: { type: [String], default: ['Hạ tầng mạng', 'Microsoft 365', 'Bảo mật', 'Học tập', 'Gia đình'] },
  defaultWorkdir: { type: String, default: '~/Desktop/Projects' },
  recentWorkdirs: { type: [String], default: [] },
  ollamaModel: { type: String, default: '' },
  pomodoroWork: { type: Number, min: 1, max: 120, default: 25 },
  pomodoroShortBreak: { type: Number, min: 1, max: 60, default: 5 },
  pomodoroLongBreak: { type: Number, min: 1, max: 90, default: 15 },
  pomodoroLongEvery: { type: Number, min: 2, max: 12, default: 4 },
  pomodoroAutoBreak: { type: Boolean, default: true },
  pomodoroSound: { type: Boolean, default: true },
  aiPlanAuto: { type: Boolean, default: false },
  aiPlanTime: { type: String, match: HHMM, default: '07:30' },
  aiPlanModel: { type: String, default: '' },
  aiPlanCapacityMin: { type: Number, min: 30, max: 960, default: 360 },
  workdayStart: { type: String, match: HHMM, default: '08:30' },
  eveningReminder: { type: Boolean, default: true },
  eveningReminderTime: { type: String, match: HHMM, default: '17:30' },
  ideaProfile: { type: String, default: '' }, // skills, hours/week, budget, interests – context for 💡 ideas
  ideaKeyArea: { type: String, default: 'Kiếm thêm thu nhập' },
  ideaComputerOnly: { type: Boolean, default: true },
  ideaAnonymous: { type: Boolean, default: true },
  ideaCapital: { type: String, default: 'Có thể bỏ thêm vốn nếu đáng' },
}, { timestamps: true });

export const SETTINGS_FIELDS = Object.keys(SettingsSchema.paths).filter((k) => !['_id', '__v', 'createdAt', 'updatedAt'].includes(k));

export default mongoose.model('Settings', SettingsSchema);
