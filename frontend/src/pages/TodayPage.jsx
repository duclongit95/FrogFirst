import PageHeader from '../components/PageHeader.jsx';
import Quote from '../components/Quote.jsx';
import AiPlanCard from '../components/AiPlanCard.jsx';
import { useNavigate } from 'react-router-dom';
import TaskRow from '../components/TaskRow.jsx';
import QuickAdd from '../components/QuickAdd.jsx';
import { AbcdeBadge } from '../components/Badges.jsx';
import { api } from '../lib/api.js';
import { useLoad } from '../lib/hooks.js';
import { useGoals } from '../lib/useGoals.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { ABCDE, groupByAbcde, setFrog } from '../lib/tasks.js';
import { fmtDateLong, fmtMin, idOf } from '../lib/format.js';

function FrogHero({ data }) {
  const { t } = useI18n();
  const { openFrogMode, openTask, refresh, toast } = useUI();
  const { frog, frogSuggestion: sug } = data;
  const choose = async () => { try { await setFrog(sug._id, data.date); refresh(); } catch (e) { toast(e.message, 'error'); } };
  return (
    <section className="card frog-hero">
      <div className="frog-hero-icon" aria-hidden>🐸</div>
      <div className="frog-hero-body">
        <div className="frog-hero-label">{t('today.frogTitle')}</div>
        {frog ? (
          <>
            <button type="button" className="frog-hero-title link" onClick={() => openTask(frog._id)}>
              <AbcdeBadge value={frog.abcde} rank={frog.abcdeRank} /> {frog.title}
            </button>
            {frog.consequence && <p className="muted" style={{ margin: '4px 0 0' }}>⚠ {frog.consequence}</p>}
            {frog.status === 'done'
              ? <p className="frog-done">{t('today.frogDone')}</p>
              : <button type="button" className="btn btn-orange btn-lg" style={{ marginTop: 12 }} onClick={() => openFrogMode(frog._id)}>🍴 {t('today.eatNow')} <span className="kbd kbd-dark">f</span></button>}
          </>
        ) : (
          <>
            <p className="muted" style={{ margin: '2px 0 8px' }}>{t('today.noFrog')}</p>
            {sug ? (
              <div className="frog-suggest">
                <span className="faint">{t('today.suggestion')}:</span>
                <button type="button" className="link" onClick={() => openTask(sug._id)}><AbcdeBadge value={sug.abcde} rank={sug.abcdeRank} /> <b>{sug.title}</b></button>
                <button type="button" className="btn btn-orange btn-sm" onClick={choose}>🐸 {t('today.chooseFrog')}</button>
              </div>
            ) : <p className="faint">{t('today.noSuggestion')}</p>}
          </>
        )}
      </div>
    </section>
  );
}

function NothingLeft() {
  const { t } = useI18n();
  const navigate = useNavigate();
  return (
    <section className="card nothing-left">
      <div><h2>{t('ideas.todayTitle')}</h2><p className="muted" style={{ margin: '4px 0 0' }}>{t('ideas.todayText')}</p></div>
      <button type="button" className="btn btn-orange" onClick={() => navigate('/ideas')}>{t('ideas.todayBtn')}</button>
    </section>
  );
}

export default function TodayPage() {
  const { t, lang } = useI18n();
  const { byId } = useGoals();
  const { data, error } = useLoad(() => api.get('/stats/today'));
  if (error) return <><PageHeader pageKey="today" /><div className="card error-box">{error.message}</div></>;
  if (!data) return <><PageHeader pageKey="today" /><p className="muted">{t('common.loading')}</p></>;
  const groups = groupByAbcde(data.tasks);
  return (
    <>
      <PageHeader pageKey="today"><span className="muted" style={{ textTransform: 'capitalize' }}>{fmtDateLong(data.date, lang)}</span></PageHeader>

      {data.tasks.length === 0 && <NothingLeft />}
      <AiPlanCard date={data.date} />

      <FrogHero data={data} />

      <div className="grid grid-4" style={{ margin: '16px 0' }}>
        <div className="card kpi">
          <div className="kpi-label">{t('today.progress')}</div>
          <div className="kpi-value">{data.progress.done}/{data.progress.total}</div>
          <div className="bar"><div style={{ width: `${data.progress.pct}%` }} /></div>
        </div>
        <div className="card kpi"><div className="kpi-label">{t('today.plannedMin')}</div><div className="kpi-value">{fmtMin(data.plannedMinutes)}</div></div>
        <div className="card kpi"><div className="kpi-label">{t('today.worked')}</div><div className="kpi-value">{fmtMin(data.workedMinutes)}</div></div>
        <div className="card kpi"><div className="kpi-label">{t('today.tomatoes')}</div><div className="kpi-value">🍅 {data.pomodoros}</div></div>
      </div>

      <section className="card" style={{ marginBottom: 16 }}>
        <h2 style={{ marginBottom: 12 }}>{t('today.abcdeList')}</h2>
        {[...ABCDE, 'none'].map((l) => (groups[l].length > 0 || ['A', 'B'].includes(l)) && (
          <div key={l} className="abc-group">
            <div className="abc-head"><AbcdeBadge value={l === 'none' ? null : l} /> <span>{t(`abcde.${l}`)}</span> <span className="faint">({groups[l].length})</span></div>
            {groups[l].map((task) => <TaskRow key={task._id} task={task} goal={byId.get(idOf(task.goal))} />)}
            {l !== 'none' && <QuickAdd defaults={{ abcde: l, plannedDate: data.date }} />}
          </div>
        ))}
        {data.doneTasks.length > 0 && (
          <div className="abc-group">
            <div className="abc-head">✓ <span>{t('today.doneToday')}</span> <span className="faint">({data.doneTasks.length})</span></div>
            {data.doneTasks.map((task) => <TaskRow key={task._id} task={task} compact />)}
          </div>
        )}
      </section>
      <Quote />
    </>
  );
}
