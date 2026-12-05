import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api } from '../lib/api.js';
import { useSettings } from '../lib/settings.jsx';
import { useI18n } from '../i18n/index.jsx';
import { useInterval } from '../lib/hooks.js';
import { useUI } from '../lib/ui.jsx';
import { addDays, ymd } from '../lib/format.js';
import { notify } from '../lib/sound.js';

const KEY = (date) => `frogfirst.evening.${date}`; // 'notified' | 'dismissed'
const store = {
  get: (k) => { try { return localStorage.getItem(k); } catch { return null; } },
  set: (k, v) => { try { localStorage.setItem(k, v); } catch { /* private mode */ } },
};

/**
 * After eveningReminderTime: if tomorrow has no tasks or no frog, show a banner and one browser
 * notification per day. "Later" hides it for the rest of the day.
 */
export default function EveningReminder() {
  const { settings } = useSettings();
  const { t } = useI18n();
  const { version } = useUI();
  const navigate = useNavigate();
  const [state, setState] = useState(null); // { noTasks, noFrog }

  const check = useCallback(async () => {
    if (!settings?.eveningReminder) { setState(null); return; }
    const now = new Date();
    const hm = `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`;
    const today = ymd(now);
    if (hm < (settings.eveningReminderTime || '17:30') || store.get(KEY(today)) === 'dismissed') { setState(null); return; }
    const tomorrow = addDays(today, 1);
    try {
      const [planned, frog] = await Promise.all([api.get(`/tasks?status=open&plannedDate=${tomorrow}`), api.get(`/tasks/frog?date=${tomorrow}`)]);
      const s = { noTasks: planned.filter((tk) => !tk.parent).length === 0, noFrog: !frog.frog };
      if (!s.noTasks && !s.noFrog) { setState(null); return; }
      setState(s);
      if (store.get(KEY(today)) !== 'notified') {
        store.set(KEY(today), 'notified');
        notify('🐸 FrogFirst', s.noTasks ? t('evening.noTasks') : t('evening.noFrog'));
      }
    } catch { /* backend offline – try again later */ }
  }, [settings?.eveningReminder, settings?.eveningReminderTime, t]);

  useEffect(() => { check(); }, [check, version]);
  useInterval(check, 60000);

  if (!state) return null;
  const later = () => { store.set(KEY(ymd()), 'dismissed'); setState(null); };
  return (
    <div className="evening-banner" role="status">
      <span className="evening-icon">🌙</span>
      <div className="evening-text">
        <b>{t('evening.title')}</b>
        <span>{state.noTasks ? t('evening.noTasks') : t('evening.noFrog')}</span>
      </div>
      <button type="button" className="btn btn-orange btn-sm" onClick={() => navigate('/planning')}>{t('evening.plan')}</button>
      <button type="button" className="btn btn-sm" onClick={later}>{t('evening.later')}</button>
    </div>
  );
}
