import { useEffect, useRef, useState } from 'react';
import { api } from '../lib/api.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { useSettings } from '../lib/settings.jsx';
import { useTimer } from '../lib/timer.jsx';
import { useNow } from '../lib/hooks.js';
import { fmtClock } from '../lib/format.js';
import Ring from './Ring.jsx';
import PomodoroPanel from './PomodoroPanel.jsx';
import { usePomodoro } from '../lib/pomodoro.jsx';
import { AbcdeBadge } from './Badges.jsx';

/**
 * Full-screen single-task mode. Deep focus uses the server timer (kind "focus") so time is logged;
 * the countdown is local. Pomodoro mode is wired to the server state machine in phase 3.
 */
export default function FrogMode() {
  const { frogTask, closeFrogMode, refresh, toast, version } = useUI();
  const { t } = useI18n();
  const { settings } = useSettings();
  const timer = useTimer();
  const pomo = usePomodoro();
  const [task, setTask] = useState(null);
  const [mode, setMode] = useState('deep');
  const [elapsedBefore, setElapsedBefore] = useState(0); // seconds accumulated before the current run
  const [runStart, setRunStart] = useState(null); // ms timestamp of the current run, null when paused
  const now = useNow(1000);
  const notified = useRef(false);

  const focusSec = (settings?.focusMinutes || 90) * 60;
  const elapsed = elapsedBefore + (runStart ? (now - runStart) / 1000 : 0);
  const remaining = focusSec - elapsed;

  useEffect(() => {
    if (!frogTask) { setTask(null); setElapsedBefore(0); setRunStart(null); notified.current = false; return; }
    if (pomo?.state?.phase !== 'idle' && pomo?.state?.task?._id === frogTask) setMode('pomodoro');
    api.get(`/tasks/${frogTask}`).then(setTask).catch((err) => { toast(err.message, 'error'); closeFrogMode(); });
  }, [frogTask, version]); // eslint-disable-line react-hooks/exhaustive-deps

  const exit = async () => {
    if (runStart) await timer.stop();
    closeFrogMode();
  };

  useEffect(() => {
    if (!frogTask) return undefined;
    const onKey = (e) => { if (e.key === 'Escape' && !document.querySelector('.modal-backdrop')) exit(); };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }); // re-bind each render so exit() sees the latest state

  useEffect(() => {
    if (runStart && remaining <= 0 && !notified.current) {
      notified.current = true;
      toast(t('frog.finished'), 'success');
      if ('Notification' in window && Notification.permission === 'granted') new Notification('FrogFirst', { body: t('frog.finished') });
    }
  }, [remaining, runStart]); // eslint-disable-line react-hooks/exhaustive-deps

  if (!frogTask || !task) return null;

  const start = async () => {
    if ('Notification' in window && Notification.permission === 'default') Notification.requestPermission().catch(() => {});
    await timer.start(task._id, 'focus');
    setRunStart(Date.now());
  };
  const pause = async () => {
    setElapsedBefore(elapsed);
    setRunStart(null);
    await timer.stop();
  };
  const done = async () => {
    try {
      await api.patch(`/tasks/${task._id}`, { status: 'done' }); // backend also stops the timer for this task
      await Promise.all([timer.sync(), pomo.sync()]);
      refresh();
      toast(t('today.frogDone'), 'success');
      closeFrogMode();
    } catch (err) { toast(err.message, 'error'); }
  };
  const toggleSub = async (s) => {
    await api.patch(`/tasks/${s._id}`, { status: s.status === 'done' ? 'todo' : 'done' });
    refresh();
  };

  return (
    <div className="frog-mode" role="dialog" aria-modal="true">
      <div className="frog-top">
        <div className="seg seg-dark">
          <button type="button" className={`seg-btn ${mode === 'deep' ? 'on' : ''}`} onClick={() => setMode('deep')}>
            {t('frog.deep', { min: settings?.focusMinutes || 90 })}
          </button>
          <button type="button" className={`seg-btn ${mode === 'pomodoro' ? 'on' : ''}`} onClick={() => setMode('pomodoro')}>🍅 {t('frog.pomodoro')}</button>
        </div>
        <button type="button" className="btn-ghost-dark" style={{ flex: 'none' }} onClick={exit}>✕ {t('frog.exit')}</button>
      </div>

      <div className="frog-center">
        <div className="frog-label">🐸 {t('frog.single')}</div>
        <h1 className="frog-title"><AbcdeBadge value={task.abcde} rank={task.abcdeRank} /> {task.title}</h1>
        {task.consequence && <p className="frog-consequence">⚠ {task.consequence}</p>}

        {mode === 'deep' ? (
          <>
            <Ring progress={elapsed / focusSec} color={remaining <= 0 ? 'var(--brand-green)' : 'var(--brand-orange)'}>
              <div className="ring-time mono">{fmtClock(Math.abs(remaining))}</div>
              <div className="ring-sub">{remaining <= 0 ? '+' : ''}{t('frog.deep', { min: settings?.focusMinutes || 90 })}</div>
            </Ring>
            <div className="frog-buttons">
              {runStart
                ? <button type="button" className="btn btn-lg" onClick={pause}>⏸ {t('frog.pause')}</button>
                : <button type="button" className="btn btn-lg btn-orange" onClick={start}>▶ {elapsed > 0 ? t('frog.resume') : t('frog.start')}</button>}
              <button type="button" className="btn btn-lg btn-primary" onClick={done}>✓ {t('frog.done')}</button>
            </div>
          </>
        ) : (
          <>
            <PomodoroPanel taskId={task._id} dark />
            <div className="frog-buttons"><button type="button" className="btn btn-lg btn-primary" onClick={done}>✓ {t('frog.done')}</button></div>
          </>
        )}

        {(task.subtasks || []).length > 0 && (
          <div className="frog-steps">
            <h3>{t('frog.steps')}</h3>
            {task.subtasks.map((s) => (
              <label key={s._id} className={`frog-step ${s.status === 'done' ? 'is-done' : ''}`}>
                <input type="checkbox" className="check" checked={s.status === 'done'} onChange={() => toggleSub(s)} />
                <span>{s.title}</span>
              </label>
            ))}
          </div>
        )}
      </div>
    </div>
  );
}
