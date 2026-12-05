import { useState } from 'react';
import PageHeader from '../components/PageHeader.jsx';
import { Modal } from '../components/Dialogs.jsx';
import { api } from '../lib/api.js';
import { useGoals } from '../lib/useGoals.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { useSettings } from '../lib/settings.jsx';
import { fmtDate, fromDateInput, toDateInput } from '../lib/format.js';

const COLORS = ['#3FA34D', '#2563EB', '#8B5CF6', '#DC2626', '#F59E0B', '#0EA5E9', '#EC4899', '#64748B'];

function GoalForm({ goal, onClose }) {
  const { t } = useI18n();
  const { refresh, toast, confirm } = useUI();
  const { settings } = useSettings();
  const [f, setF] = useState(() => ({
    title: '', description: '', horizon: 'quarter', keyArea: '', priority: 2, color: COLORS[0], status: 'active',
    ...goal, deadline: toDateInput(goal?.deadline),
  }));
  const set = (k) => (e) => setF((x) => ({ ...x, [k]: e.target.value }));
  const save = async () => {
    if (!f.title.trim()) return toast(t('task.titleRequired'), 'error');
    const body = { ...f, priority: Number(f.priority), deadline: fromDateInput(f.deadline) };
    try {
      if (goal?._id) await api.patch(`/goals/${goal._id}`, body); else await api.post('/goals', body);
      refresh(); onClose();
    } catch (e) { toast(e.message, 'error'); }
  };
  const remove = async () => {
    if (!(await confirm(t('goals.deleteConfirm', { title: goal.title }), { danger: true, okLabel: t('common.delete') }))) return;
    await api.del(`/goals/${goal._id}`); refresh(); onClose();
  };
  return (
    <Modal title={goal?._id ? t('goals.edit') : t('goals.new').replace('+ ', '')} onClose={onClose} width={560}>
      <div className="grid" style={{ gap: 12 }}>
        <label className="field"><span>{t('goals.title')}</span><input className="input" autoFocus value={f.title} onChange={set('title')} /></label>
        <label className="field"><span>{t('task.description')}</span><textarea className="textarea" value={f.description} onChange={set('description')} /></label>
        <div className="grid grid-2">
          <label className="field"><span>{t('goals.horizon')}</span>
            <select className="select" value={f.horizon} onChange={set('horizon')}>{['year', 'quarter', 'month', 'week'].map((h) => <option key={h} value={h}>{t(`horizon.${h}`)}</option>)}</select></label>
          <label className="field"><span>{t('goals.priority')}</span>
            <select className="select" value={f.priority} onChange={set('priority')}>{[3, 2, 1].map((p) => <option key={p} value={p}>{'★'.repeat(p)}</option>)}</select></label>
          <label className="field"><span>{t('task.keyArea')}</span>
            <select className="select" value={f.keyArea} onChange={set('keyArea')}>
              <option value="">{t('common.none')}</option>
              {[...new Set([...(settings?.keyAreas || []), f.keyArea].filter(Boolean))].map((k) => <option key={k}>{k}</option>)}
            </select></label>
          <label className="field"><span>{t('goals.deadline')}</span><input className="input" type="date" value={f.deadline} onChange={set('deadline')} /></label>
          <label className="field"><span>{t('goals.status')}</span>
            <select className="select" value={f.status} onChange={set('status')}>{['active', 'achieved', 'dropped'].map((s) => <option key={s} value={s}>{t(`goals.${s}`)}</option>)}</select></label>
          <div className="field"><span>{t('goals.color')}</span>
            <div className="swatches">{COLORS.map((c) => (
              <button key={c} type="button" className={`swatch ${f.color === c ? 'on' : ''}`} style={{ background: c }} onClick={() => setF((x) => ({ ...x, color: c }))} aria-label={c} />
            ))}</div></div>
        </div>
      </div>
      <div className="modal-actions">
        {goal?._id && <button type="button" className="btn btn-danger" onClick={remove} style={{ marginRight: 'auto' }}>{t('common.delete')}</button>}
        <button type="button" className="btn" onClick={onClose}>{t('common.cancel')}</button>
        <button type="button" className="btn btn-primary" onClick={save}>{t('common.save')}</button>
      </div>
    </Modal>
  );
}

export default function GoalsPage() {
  const { t, lang } = useI18n();
  const { newTask } = useUI();
  const { goals } = useGoals();
  const [editing, setEditing] = useState(null);
  const order = { active: 0, achieved: 1, dropped: 2 };
  const sorted = [...goals].sort((a, b) => order[a.status] - order[b.status] || b.priority - a.priority);
  return (
    <>
      <PageHeader pageKey="goals"><button type="button" className="btn btn-primary" onClick={() => setEditing({})}>{t('goals.new')}</button></PageHeader>
      {goals.length === 0 && <div className="card empty">{t('goals.empty')}</div>}
      <div className="goal-grid">
        {sorted.map((g) => (
          <article key={g._id} className={`card goal-card ${g.status !== 'active' ? 'is-muted' : ''}`} style={{ '--goal': g.color }}>
            <div className="goal-top">
              <span className="chip">{t(`horizon.${g.horizon}`)}</span>
              <span className="goal-stars" title={t('goals.priority')}>{'★'.repeat(g.priority)}</span>
              {g.status !== 'active' && <span className="chip">{t(`goals.${g.status}`)}</span>}
            </div>
            <h3 className="goal-title" onClick={() => setEditing(g)}>{g.title}</h3>
            {g.description && <p className="muted goal-desc">{g.description}</p>}
            <div className="goal-meta">
              {g.keyArea && <span>🎯 {g.keyArea}</span>}
              {g.deadline && <span>📅 {fmtDate(g.deadline, lang)}</span>}
            </div>
            <div className="bar"><div style={{ width: `${g.progress}%`, background: g.color }} /></div>
            <div className="goal-foot">
              <span className="faint">{t('goals.progress', { done: g.doneCount, total: g.taskCount })} · {g.progress}%</span>
              <span style={{ flex: 1 }} />
              <button type="button" className="btn btn-sm" onClick={() => setEditing(g)}>{t('common.edit')}</button>
              <button type="button" className="btn btn-sm btn-primary" onClick={() => newTask({ goal: g._id, keyArea: g.keyArea })}>{t('goals.addTask')}</button>
            </div>
          </article>
        ))}
      </div>
      {editing && <GoalForm goal={editing} onClose={() => setEditing(null)} />}
    </>
  );
}
