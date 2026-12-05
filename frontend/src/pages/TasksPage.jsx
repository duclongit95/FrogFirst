import { useState } from 'react';
import PageHeader from '../components/PageHeader.jsx';
import TaskRow from '../components/TaskRow.jsx';
import { api } from '../lib/api.js';
import { useLoad } from '../lib/hooks.js';
import { useGoals } from '../lib/useGoals.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { compareTasks } from '../lib/sort.js';
import { idOf } from '../lib/format.js';

export default function TasksPage() {
  const { t } = useI18n();
  const { newTask } = useUI();
  const { goals, byId } = useGoals();
  const [status, setStatus] = useState('open');
  const [goal, setGoal] = useState('');
  const [q, setQ] = useState('');
  const { data } = useLoad(() => api.get(`/tasks?status=${status}${goal ? `&goal=${goal}` : ''}`), [status, goal]);
  const needle = q.trim().toLowerCase();
  const all = data || [];
  const childrenOf = new Map();
  for (const tk of all) if (tk.parent) childrenOf.set(idOf(tk.parent), [...(childrenOf.get(idOf(tk.parent)) || []), tk]);
  const roots = all
    .filter((tk) => !tk.parent || !all.some((p) => p._id === idOf(tk.parent)))
    .filter((tk) => !needle || `${tk.title} ${tk.description} ${(tk.tags || []).join(' ')}`.toLowerCase().includes(needle))
    .sort(compareTasks);

  return (
    <>
      <PageHeader pageKey="tasks">
        <button type="button" className="btn btn-primary" onClick={() => newTask(goal && goal !== 'none' ? { goal } : {})}>{t('common.newTask')}</button>
      </PageHeader>
      <div className="toolbar">
        <div className="seg">
          {['open', 'done', 'archived'].map((s) => (
            <button key={s} type="button" className={`seg-btn ${status === s ? 'on' : ''}`} onClick={() => setStatus(s)}>{t(`filter.${s}`)}</button>
          ))}
        </div>
        <select className="select" style={{ maxWidth: 260 }} value={goal} onChange={(e) => setGoal(e.target.value)}>
          <option value="">{t('filter.allGoals')}</option>
          <option value="none">{t('common.noGoal')}</option>
          {goals.map((g) => <option key={g._id} value={g._id}>{g.title}</option>)}
        </select>
        <input className="input" style={{ maxWidth: 280 }} placeholder={t('common.search')} value={q} onChange={(e) => setQ(e.target.value)} />
        <span className="faint">{t('filter.count', { n: roots.length })}</span>
      </div>
      <div className="card list-card">
        {roots.length === 0 && <div className="empty">{t('pareto.empty')}</div>}
        {roots.map((tk) => (
          <div key={tk._id}>
            <TaskRow task={tk} goal={byId.get(idOf(tk.goal))} />
            {(childrenOf.get(tk._id) || []).map((c) => <div key={c._id} className="child-row"><TaskRow task={c} compact /></div>)}
          </div>
        ))}
      </div>
    </>
  );
}
