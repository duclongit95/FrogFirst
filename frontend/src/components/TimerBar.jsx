import { useTimer } from '../lib/timer.jsx';
import { usePomodoro } from '../lib/pomodoro.jsx';
import { useNow } from '../lib/hooks.js';
import { useI18n } from '../i18n/index.jsx';
import { useUI } from '../lib/ui.jsx';
import { fmtClock } from '../lib/format.js';

/** Floating bar at the bottom: the running pomodoro or the manual timer (only one can run). */
export default function TimerBar() {
  const { active, stop } = useTimer();
  const pomo = usePomodoro();
  const { t } = useI18n();
  const { openTask } = useUI();
  const now = useNow(1000);

  if (pomo?.active) {
    const s = pomo.state;
    return (
      <div className={`timer-bar pomo-${s.phase}`} role="status">
        <span>{s.phase === 'work' ? '🍅' : '☕'}</span>
        <span className="faint">{t(`pomo.phase.${s.phase}`)}{s.running ? '' : ` · ${t('pomo.paused')}`}</span>
        <button type="button" className="timer-task" onClick={() => s.task && openTask(s.task._id)}>{s.task?.title || t('timer.noTask')}</button>
        <span className="timer-clock mono">{fmtClock(pomo.remaining)}</span>
        {s.running
          ? <button type="button" className="btn btn-sm" onClick={pomo.pause}>⏸</button>
          : <button type="button" className="btn btn-sm" onClick={pomo.resume}>▶</button>}
        {s.phase === 'work' && <button type="button" className="btn btn-sm" title={t('pomo.interrupt')} onClick={pomo.interrupt}>⚡</button>}
        <button type="button" className="btn btn-sm" title={t('pomo.stop')} onClick={pomo.stop}>⏹</button>
      </div>
    );
  }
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
