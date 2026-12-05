const pad = (n) => String(n).padStart(2, '0');

export function ymd(date = new Date()) {
  const d = new Date(date);
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}
export function parseYmd(s) { const [y, m, d] = s.split('-').map(Number); return new Date(y, m - 1, d); }
export function addDays(s, n) { const d = parseYmd(s); d.setDate(d.getDate() + n); return ymd(d); }
export function weekStart(s = ymd()) { const d = parseYmd(s); d.setDate(d.getDate() - ((d.getDay() + 6) % 7)); return ymd(d); }

/** 135 -> "2h 15'" */
export function fmtMin(min) {
  const m = Math.round(min || 0);
  if (m < 60) return `${m}′`;
  const h = Math.floor(m / 60); const r = m % 60;
  return r ? `${h}h ${pad(r)}′` : `${h}h`;
}
/** seconds -> "12:34" or "1:02:03" */
export function fmtClock(sec) {
  const s = Math.max(0, Math.floor(sec));
  const h = Math.floor(s / 3600); const m = Math.floor((s % 3600) / 60); const r = s % 60;
  return h ? `${h}:${pad(m)}:${pad(r)}` : `${pad(m)}:${pad(r)}`;
}
export function fmtDate(value, lang = 'vi') {
  if (!value) return '';
  const d = typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value) ? parseYmd(value) : new Date(value);
  return d.toLocaleDateString(lang === 'vi' ? 'vi-VN' : 'en-GB', { day: '2-digit', month: '2-digit' });
}
export function fmtDateLong(value, lang = 'vi') {
  const d = typeof value === 'string' ? parseYmd(value) : new Date(value);
  return d.toLocaleDateString(lang === 'vi' ? 'vi-VN' : 'en-GB', { weekday: 'long', day: 'numeric', month: 'long' });
}
/** Date -> value for <input type="date"> */
export const toDateInput = (v) => (v ? ymd(v) : '');
/** <input type="date"> value -> ISO at 17:00 local (end of working day) */
export const fromDateInput = (s) => (s ? new Date(`${s}T17:00:00`).toISOString() : null);

export const isOverdue = (task) => task.dueDate && new Date(task.dueDate) < new Date() && task.status !== 'done';
export const idOf = (v) => (v == null ? null : String(v._id ?? v));
