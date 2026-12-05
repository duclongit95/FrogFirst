import { useEffect, useState } from 'react';
import PageHeader from '../components/PageHeader.jsx';
import PomodoroPanel from '../components/PomodoroPanel.jsx';
import { api } from '../lib/api.js';
import { useLoad } from '../lib/hooks.js';
import { usePomodoro } from '../lib/pomodoro.jsx';
import { useI18n } from '../i18n/index.jsx';
import { compareTasks } from '../lib/sort.js';
import { fmtMin, ymd } from '../lib/format.js';

export default function PomodoroPage() {
  const { t } = useI18n();
  const p = usePomodoro();
  const { data } = useLoad(() => api.get('/tasks?status=open'));
  const tasks = (data || []).filter((tk) => !tk.parent).sort(compareTasks);
  const [taskId, setTaskId] = useState('');

  // default selection: the running pomodoro's task, else today's frog, else the first task
  useEffect(() => {
    if (taskId || !tasks.length) return;
    const running = p?.state?.task?._id;
    setTaskId(running || tasks.find((tk) => tk.frogDate === ymd())?._id || tasks[0]._id);
  }, [tasks.length, p?.state?.task?._id]); // eslint-disable-line react-hooks/exhaustive-deps

  if (!p?.data) return <><PageHeader pageKey="pomodoro" /><p className="muted">{t('common.loading')}</p></>;
  const { today, config } = p;
  return (
    <>
      <PageHeader pageKey="pomodoro" />
      <div className="grid pomo-layout">
        <section className="card pomo-main">
          <label className="field" style={{ width: '100%', maxWidth: 520 }}>
            <span>{t('pomo.task')}</span>
            <select className="select" value={taskId} onChange={(e) => setTaskId(e.target.value)}>
              <option value="">{t('timer.noTask')}</option>
              {tasks.map((tk) => <option key={tk._id} value={tk._id}>{tk.frogDate === ymd() ? '🐸 ' : ''}{tk.abcde ? `${tk.abcde}${tk.abcdeRank || ''} · ` : ''}{tk.title}{tk.pomodoros ? ` (🍅${tk.pomodoros})` : ''}</option>)}
            </select>
          </label>
          <PomodoroPanel taskId={taskId || null} />
          <p className="faint">{t('pomo.configLine', { work: config.work, short: config.short, long: config.long, every: config.longEvery })}</p>
        </section>
        <aside className="grid" style={{ alignContent: 'start' }}>
          <div className="grid grid-3">
            <div className="card kpi"><div className="kpi-label">{t('pomo.todayCount')}</div><div className="kpi-value">🍅 {today.pomodoros}</div></div>
            <div className="card kpi"><div className="kpi-label">{t('pomo.focusMin')}</div><div className="kpi-value">{fmtMin(today.focusMinutes)}</div></div>
            <div className="card kpi"><div className="kpi-label">{t('pomo.interruptions')}</div><div className="kpi-value">⚡ {today.interruptions + (p.state.interruptions || 0)}</div></div>
          </div>
          <section className="card">
            <h3 style={{ marginBottom: 8 }}>{t('pomo.guideTitle')}</h3>
            <ol className="guide">{t('pomo.guide').map((g) => <li key={g}>{g}</li>)}</ol>
          </section>
        </aside>
      </div>
    </>
  );
}
