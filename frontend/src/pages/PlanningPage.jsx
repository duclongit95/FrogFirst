import { useState } from 'react';
import PageHeader from '../components/PageHeader.jsx';
import TaskRow from '../components/TaskRow.jsx';
import { api } from '../lib/api.js';
import { useLoad } from '../lib/hooks.js';
import { useGoals } from '../lib/useGoals.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { compareTasks } from '../lib/sort.js';
import { addDays, fmtDateLong, fmtMin, idOf, ymd } from '../lib/format.js';

const defaultDate = () => (new Date().getHours() >= 15 ? addDays(ymd(), 1) : ymd());
const LIMIT_MIN = 8 * 60;

export default function PlanningPage() {
  const { t, lang } = useI18n();
  const { refresh, toast, newTask } = useUI();
  const { byId } = useGoals();
  const [date, setDate] = useState(defaultDate);
  const [over, setOver] = useState(false);
  const { data } = useLoad(() => api.get('/tasks?status=open'));
  const tasks = (data || []).filter((tk) => !tk.parent);
  const today = ymd();
  const unplanned = tasks.filter((tk) => !tk.plannedDate || tk.plannedDate < today).sort(compareTasks);
  const plan = tasks.filter((tk) => tk.plannedDate === date).sort((a, b) => (a.order ?? 0) - (b.order ?? 0) || compareTasks(a, b));
  const total = plan.reduce((s, tk) => s + (tk.estimateMin || 0), 0);
  const frog = tasks.find((tk) => tk.frogDate === date);

  const run = async (fn) => { try { await fn(); refresh(); } catch (e) { toast(e.message, 'error'); } };
  const add = (tk) => run(() => api.patch(`/tasks/${tk._id}`, { plannedDate: date, order: plan.length }));
  const remove = (tk) => run(() => api.patch(`/tasks/${tk._id}`, { plannedDate: null, timeBlock: null, ...(tk.frogDate === date ? { frogDate: null } : {}) }));
  const makeFrog = (tk) => run(() => api.patch(`/tasks/${tk._id}`, { frogDate: date }));
  const move = (i, dir) => {
    const next = [...plan];
    const j = i + dir;
    if (j < 0 || j >= next.length) return;
    [next[i], next[j]] = [next[j], next[i]];
    run(() => api.post('/tasks/bulk', { items: next.map((tk, k) => ({ id: tk._id, order: k })) }));
  };

  return (
    <>
      <PageHeader pageKey="planning">
        <label className="field" style={{ flexDirection: 'row', alignItems: 'center', gap: 8 }}>
          <span>{t('planning.date')}</span>
          <input className="input" type="date" value={date} onChange={(e) => e.target.value && setDate(e.target.value)} style={{ width: 170 }} />
        </label>
      </PageHeader>
      <p className="quote" style={{ marginBottom: 16 }}>{t('planning.tip')}</p>
      <div className="grid grid-2 planning">
        <section className="card">
          <div className="section-head"><h2>{t('planning.unplanned')}</h2><span className="faint">{unplanned.length}</span>
            <button type="button" className="btn btn-sm" style={{ marginLeft: 'auto' }} onClick={() => newTask({ plannedDate: date })}>{t('common.newTask')}</button></div>
          {unplanned.map((tk) => (
            <TaskRow key={tk._id} task={tk} goal={byId.get(idOf(tk.goal))} draggable
              onDragStart={(e) => e.dataTransfer.setData('text/task-id', tk._id)}
              actions={<button type="button" className="icon-btn" title={t('planning.add')} onClick={() => add(tk)}>＋</button>} />
          ))}
        </section>
        <section className={`card drop-zone ${over ? 'is-over' : ''}`}
          onDragOver={(e) => { e.preventDefault(); setOver(true); }} onDragLeave={() => setOver(false)}
          onDrop={(e) => { e.preventDefault(); setOver(false); const tk = tasks.find((x) => x._id === e.dataTransfer.getData('text/task-id')); if (tk) add(tk); }}>
          <div className="section-head">
            <h2 style={{ textTransform: 'capitalize' }}>{t('planning.plan', { date: fmtDateLong(date, lang) })}</h2>
            <span className={`chip ${total > LIMIT_MIN ? 'chip-danger' : ''}`} style={{ marginLeft: 'auto' }}>{t('planning.total', { min: fmtMin(total) })}</span>
          </div>
          {total > LIMIT_MIN && <div className="warn-box">{t('planning.over')}</div>}
          <div className="frog-pick">🐸 <b>{t('planning.frog')}:</b> {frog ? frog.title : <span className="faint">{t('today.noFrog')}</span>}</div>
          {plan.length === 0 && <div className="empty">{t('planning.empty')}</div>}
          {plan.map((tk, i) => (
            <TaskRow key={tk._id} task={tk} goal={byId.get(idOf(tk.goal))}
              actions={(
                <>
                  <button type="button" className={`icon-btn ${tk.frogDate === date ? 'on' : ''}`} title={t('planning.pickFrog')} onClick={() => makeFrog(tk)}>🐸</button>
                  <button type="button" className="icon-btn" onClick={() => move(i, -1)} disabled={i === 0}>↑</button>
                  <button type="button" className="icon-btn" onClick={() => move(i, 1)} disabled={i === plan.length - 1}>↓</button>
                  <button type="button" className="icon-btn" title={t('planning.remove')} onClick={() => remove(tk)}>✕</button>
                </>
              )} />
          ))}
        </section>
      </div>
    </>
  );
}
