import Ring from './Ring.jsx';
import { usePomodoro } from '../lib/pomodoro.jsx';
import { useI18n } from '../i18n/index.jsx';
import { fmtClock } from '../lib/format.js';

const COLORS = { work: '#EF4444', short_break: '#3FA34D', long_break: '#0EA5E9', idle: '#64748B' };

/**
 * Ring + controls for the pomodoro. `taskId` is the task a new pomodoro will be started for.
 * `dark` styles it for Frog Mode.
 */
export default function PomodoroPanel({ taskId, dark = false, size = 260 }) {
  const p = usePomodoro();
  const { t } = useI18n();
  if (!p.data) return null;
  const { state, remaining, total } = p;
  const otherTask = state.phase !== 'idle' && taskId && state.task && state.task._id !== taskId;
  const phaseLabel = t(`pomo.phase.${state.phase}`);
  return (
    <div className={`pomo-panel ${dark ? 'is-dark' : ''}`}>
      <Ring progress={state.phase === 'idle' ? 0 : 1 - remaining / (total || 1)} color={COLORS[state.phase]} size={size}>
        <div className="ring-time mono" style={dark ? undefined : { color: 'var(--text)' }}>
          {fmtClock(state.phase === 'idle' ? (p.config.work * 60) : remaining)}
        </div>
        <div className="ring-sub">{phaseLabel}{!state.running && state.phase !== 'idle' ? ` · ${t('pomo.paused')}` : ''}</div>
        <div className="pomo-dots" title={t('pomo.cycle')}>
          {Array.from({ length: p.config.longEvery }, (_, i) => <span key={i} className={i < state.cycle ? 'on' : ''} />)}
        </div>
      </Ring>
      {otherTask && <p className="faint">{t('pomo.otherTask', { title: state.task.title })}</p>}
      <div className="pomo-buttons">
        {state.phase === 'idle' || otherTask ? (
          <button type="button" className="btn btn-lg btn-pomo" onClick={() => p.start(taskId)}>▶ {t('pomo.start')}</button>
        ) : (
          <>
            {state.running
              ? <button type="button" className="btn btn-lg" onClick={p.pause}>⏸ {t('pomo.pause')}</button>
              : <button type="button" className="btn btn-lg btn-pomo" onClick={p.resume}>▶ {state.phase === 'work' ? t('pomo.resume') : t('pomo.startBreak')}</button>}
            {state.phase === 'work' && <button type="button" className="btn btn-lg" onClick={p.interrupt} title={t('pomo.interruptHint')}>⚡ {t('pomo.interrupt')} {state.interruptions > 0 ? `(${state.interruptions})` : ''}</button>}
            <button type="button" className="btn btn-lg" onClick={p.skip} title={state.phase === 'work' ? t('pomo.skipHint') : ''}>⏭ {t('pomo.skip')}</button>
            <button type="button" className="btn btn-lg" onClick={p.stop}>⏹ {t('pomo.stop')}</button>
          </>
        )}
      </div>
    </div>
  );
}
