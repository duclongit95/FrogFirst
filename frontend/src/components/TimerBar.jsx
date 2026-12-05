import { useTimer } from '../lib/timer.jsx';
import { useNow } from '../lib/hooks.js';
import { useI18n } from '../i18n/index.jsx';
import { useUI } from '../lib/ui.jsx';
import { fmtClock } from '../lib/format.js';

/** Floating bar at the bottom while a manual timer runs. */
export default function TimerBar() {
  const { active, stop } = useTimer();
  const { t } = useI18n();
  const { openTask } = useUI();
  const now = useNow(1000);
  if (!active) return null;
  const sec = (now - new Date(active.start).getTime()) / 1000;
  return (
    <div className="timer-bar" role="status">
      <span className="live-dot" />
      <span className="faint">{active.kind === 'focus' ? '🎯' : '⏱'} {t('timer.running')}</span>
      <button type="button" className="timer-task" onClick={() => active.task && openTask(active.task._id)}>
        {active.task?.title || t('timer.noTask')}
      </button>
      <span className="timer-clock mono">{fmtClock(sec)}</span>
      <button type="button" className="btn btn-sm" onClick={stop}>⏹ {t('timer.stop')}</button>
    </div>
  );
}
