import { useEffect, useState } from 'react';
import { api } from '../lib/api.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { useSettings } from '../lib/settings.jsx';
import { useTimer } from '../lib/timer.jsx';
import { usePomodoro } from '../lib/pomodoro.jsx';
import { ABCDE, QUADRANTS } from '../lib/tasks.js';
import { fromDateInput, toDateInput, ymd, idOf } from '../lib/format.js';
import { AbcdeBadge } from './Badges.jsx';
import AiHistory from './AiHistory.jsx';
import AiButtons from './AiButtons.jsx';

const EMPTY = {
  title: '', description: '', goal: '', keyArea: '', abcde: null, abcdeRank: '', consequence: '', impact: 5, effort: 5,
  quadrant: null, dueDate: '', plannedDate: '', estimateMin: '', tbStart: '', tbEnd: '', status: 'todo', tags: '',
};

function toForm(task) {
  return {
    ...EMPTY,
    ...task,
    goal: idOf(task.goal) || '',
    abcdeRank: task.abcdeRank ?? '',
    dueDate: toDateInput(task.dueDate),
    plannedDate: task.plannedDate || '',
    estimateMin: task.estimateMin ?? '',
    tbStart: task.timeBlock?.start || '',
    tbEnd: task.timeBlock?.end || '',
    tags: (task.tags || []).join(', '),
    _origStatus: task.status || 'todo',
  };
}

function toPayload(f) {
  return {
    title: f.title.trim(), description: f.description, goal: f.goal || null, keyArea: f.keyArea, abcde: f.abcde || null,
    abcdeRank: f.abcdeRank === '' ? null : Number(f.abcdeRank), consequence: f.consequence,
    impact: Number(f.impact), effort: Number(f.effort), quadrant: f.quadrant || null,
    dueDate: fromDateInput(f.dueDate), plannedDate: f.plannedDate || null,
    estimateMin: f.estimateMin === '' ? null : Number(f.estimateMin),
    timeBlock: f.tbStart && f.tbEnd ? { start: f.tbStart, end: f.tbEnd } : null,
    ...(f.status !== f._origStatus ? { status: f.status } : {}),
    tags: f.tags.split(',').map((s) => s.trim()).filter(Boolean),
  };
}

export default function TaskDrawer() {
  const { drawer, closeDrawer, refresh, toast, confirm, openFrogMode, openTask, openDelegate, openAssist, version } = useUI();
  const { t } = useI18n();
  const { settings } = useSettings();
  const timer = useTimer();
  const pomo = usePomodoro();
  const [form, setForm] = useState(null);
  const [task, setTask] = useState(null);
  const [goals, setGoals] = useState([]);
  const [subTitle, setSubTitle] = useState('');
  const [saving, setSaving] = useState(false);
  const isNew = drawer && !drawer.id;

  useEffect(() => {
    if (!drawer) { setForm(null); setTask(null); return; }
    api.get('/goals').then(setGoals).catch(() => {});
    if (drawer.id) {
      api.get(`/tasks/${drawer.id}`).then((tk) => {
        setTask(tk);
        const fresh = toForm(tk);
        setForm((f) => {
          if (!f || f._id !== tk._id || !f._orig) return { ...fresh, _orig: fresh };
          // keep fields the user is editing; take every untouched field from the server (timer, ✨ assist, mark done…)
          const merged = { ...f };
          for (const k of Object.keys(fresh)) if (k !== '_orig' && f[k] === f._orig[k]) merged[k] = fresh[k];
          return { ...merged, _orig: fresh, _origStatus: fresh._origStatus };
        });
      })
      .catch((err) => { toast(err.message, 'error'); closeDrawer(); });
    } else {
      setTask(null);
      setForm(toForm({ ...EMPTY, ...drawer.defaults }));
    }
  }, [drawer, version]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (!drawer) return undefined;
    const onKey = (e) => { if (e.key === 'Escape' && !document.querySelector('.modal-backdrop')) closeDrawer(); };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [drawer, closeDrawer]);

  if (!drawer || !form) return null;
  const set = (k) => (e) => setForm((f) => ({ ...f, [k]: e?.target ? e.target.value : e }));

  const save = async (close = true) => {
    if (!form.title.trim()) { toast(t('task.titleRequired'), 'error'); return null; }
    setSaving(true);
    try {
      const payload = toPayload(form);
      const saved = isNew ? await api.post('/tasks', payload) : await api.patch(`/tasks/${task._id}`, payload);
      refresh();
      toast(t('common.saved'), 'success');
      if (close) closeDrawer(); else if (isNew) openTask(saved._id);
      return saved;
    } catch (err) {
      toast(err.message, 'error');
      return null;
    } finally { setSaving(false); }
  };

  const quick = async (patch, msg) => {
    try { await api.patch(`/tasks/${task._id}`, patch); refresh(); if (msg) toast(msg, 'success'); } catch (err) { toast(err.message, 'error'); }
  };
  const remove = async () => {
    if (!(await confirm(t('task.deleteConfirm', { title: task.title }), { danger: true, okLabel: t('common.delete') }))) return;
    try { await api.del(`/tasks/${task._id}`); refresh(); closeDrawer(); } catch (err) { toast(err.message, 'error'); }
  };
  const addSub = async (e) => {
    e.preventDefault();
    if (!subTitle.trim()) return;
    try {
      await api.post('/tasks', { title: subTitle.trim(), parent: task._id, abcde: task.abcde, estimateMin: settings?.pomodoroWork || 25 });
      setSubTitle(''); refresh();
    } catch (err) { toast(err.message, 'error'); }
  };
  const toggleSub = (s) => api.patch(`/tasks/${s._id}`, { status: s.status === 'done' ? 'todo' : 'done' }).then(refresh);

  const isFrog = task?.frogDate === ymd();
  const timing = timer.activeTaskId && timer.activeTaskId === task?._id;
  const keyAreas = settings?.keyAreas || [];

  return (
    <div className="drawer-backdrop" onClick={closeDrawer}>
      <aside className="drawer" role="dialog" aria-modal="true" onClick={(e) => e.stopPropagation()}>
        <header className="drawer-head">
          <h2>{isNew ? t('task.newTitle') : t('task.editTitle')}</h2>
          {task && <span className="faint">{t('task.value')}: <b>{task.value?.toFixed(2)}</b>{task.top20 && <span className="star"> ★ {t('task.top20')}</span>}</span>}
          <button type="button" className="icon-btn" onClick={closeDrawer} aria-label={t('common.close')}>✕</button>
        </header>

        {task && (
          <div className="drawer-actions">
            <button type="button" className={`btn btn-sm ${isFrog ? 'btn-orange' : ''}`} onClick={() => quick({ frogDate: isFrog ? null : ymd() })}>
              🐸 {isFrog ? t('task.unsetFrog') : t('task.setFrog')}
            </button>
            <button type="button" className="btn btn-sm" onClick={() => { closeDrawer(); openFrogMode(task._id); }}>🎯 {t('task.frogMode')}</button>
            <button type="button" className="btn btn-sm" onClick={() => pomo.start(task._id)}>🍅 {t('task.pomodoro')}</button>
            <button type="button" className="btn btn-sm" onClick={() => (timing ? timer.stop() : timer.start(task._id))}>
              {timing ? `⏹ ${t('task.stopTimer')}` : `⏱ ${t('task.startTimer')}`}
            </button>
            <button type="button" className="btn btn-sm btn-ai" onClick={() => openDelegate(task)}>🤖 {t('task.delegate')}</button>
            <AiButtons labelKey="task.aiAssist" size="btn-sm" primary={false} onRun={(agent) => openAssist(task, agent)} />
          </div>
        )}

        <div className="drawer-body">
          <label className="field"><span>{t('task.title')}</span>
            <input className="input input-lg" value={form.title} onChange={set('title')} autoFocus={isNew}
              onKeyDown={(e) => { if (e.key === 'Enter') save(); }} />
          </label>

          <div className="field"><span>{t('task.abcde')}</span>
            <div className="seg">
              {ABCDE.map((l) => (
                <button key={l} type="button" className={`seg-btn ${form.abcde === l ? `on on-${l}` : ''}`} title={t(`abcde.hint${l}`)}
                  onClick={() => setForm((f) => ({ ...f, abcde: f.abcde === l ? null : l }))}>{t(`abcde.${l}`)}</button>
              ))}
              <input className="input rank" type="number" min="1" placeholder={t('task.rank')} value={form.abcdeRank} onChange={set('abcdeRank')} />
            </div>
          </div>

          <label className="field"><span>{t('task.consequence')}</span>
            <input className="input" value={form.consequence} onChange={set('consequence')} />
          </label>

          <div className="grid grid-2">
            <label className="field"><span>{t('task.impact')}: <b>{form.impact}</b></span>
              <input type="range" min="1" max="10" value={form.impact} onChange={set('impact')} />
            </label>
            <label className="field"><span>{t('task.effort')}: <b>{form.effort}</b></span>
              <input type="range" min="1" max="10" value={form.effort} onChange={set('effort')} />
            </label>
          </div>

          <div className="grid grid-2">
            <label className="field"><span>{t('task.goal')}</span>
              <select className="select" value={form.goal} onChange={set('goal')}>
                <option value="">{t('common.noGoal')}</option>
                {goals.filter((g) => g.status === 'active' || g._id === form.goal).map((g) => <option key={g._id} value={g._id}>{g.title}</option>)}
              </select>
            </label>
            <label className="field"><span>{t('task.keyArea')}</span>
              <select className="select" value={form.keyArea} onChange={set('keyArea')}>
                <option value="">{t('common.none')}</option>
                {[...new Set([...keyAreas, form.keyArea].filter(Boolean))].map((k) => <option key={k} value={k}>{k}</option>)}
              </select>
            </label>
            <label className="field"><span>{t('task.dueDate')}</span>
              <input className="input" type="date" value={form.dueDate} onChange={set('dueDate')} />
            </label>
            <label className="field"><span>{t('task.plannedDate')}</span>
              <input className="input" type="date" value={form.plannedDate} onChange={set('plannedDate')} />
            </label>
            <label className="field"><span>{t('task.estimate')}</span>
              <input className="input" type="number" min="0" step="5" value={form.estimateMin} onChange={set('estimateMin')} />
            </label>
            <label className="field"><span>{t('task.quadrant')}</span>
              <select className="select" value={form.quadrant || ''} onChange={(e) => setForm((f) => ({ ...f, quadrant: e.target.value || null }))}>
                <option value="">{t('quadrant.auto', { q: task?.suggestedQuadrant || '…' })}</option>
                {QUADRANTS.map((q) => <option key={q} value={q}>{q} · {t(`quadrant.${q}`)}</option>)}
              </select>
            </label>
            <label className="field"><span>{t('task.timeBlock')}</span>
              <div style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
                <input className="input" type="time" step="1800" value={form.tbStart} onChange={set('tbStart')} />–
                <input className="input" type="time" step="1800" value={form.tbEnd} onChange={set('tbEnd')} />
              </div>
            </label>
            <label className="field"><span>{t('task.status')}</span>
              <select className="select" value={form.status} onChange={set('status')}>
                {['todo', 'doing', 'ai_running', 'review', 'done', 'archived'].map((s) => <option key={s} value={s}>{t(`status.${s}`)}</option>)}
              </select>
            </label>
          </div>

          <label className="field"><span>{t('task.description')}</span>
            <textarea className="textarea" rows={4} value={form.description} onChange={set('description')} />
          </label>
          <label className="field"><span>{t('task.tags')}</span>
            <input className="input" value={form.tags} onChange={set('tags')} />
          </label>

          {task && (
            <section className="drawer-section">
              <h3>{t('task.subtasks')}</h3>
              {(task.subtasks || []).map((s) => (
                <div key={s._id} className={`sub-row ${s.status === 'done' ? 'is-done' : ''}`}>
                  <input type="checkbox" className="check" checked={s.status === 'done'} onChange={() => toggleSub(s)} />
                  <AbcdeBadge value={s.abcde} />
                  <button type="button" className="link" onClick={() => openTask(s._id)}>{s.title}</button>
                  {s.estimateMin ? <span className="faint">{s.estimateMin}′</span> : null}
                </div>
              ))}
              <form onSubmit={addSub}><input className="input" value={subTitle} onChange={(e) => setSubTitle(e.target.value)} placeholder={t('task.addSubtask')} /></form>
            </section>
          )}

          {task && (
            <section className="drawer-section">
              <h3>{t('task.aiHistory')}</h3>
              <AiHistory taskId={task._id} />
            </section>
          )}
        </div>

        <footer className="drawer-foot">
          {task && <button type="button" className="btn btn-danger" onClick={remove}>{t('common.delete')}</button>}
          <span style={{ flex: 1 }} />
          {task && task.status !== 'done' && (
            <button type="button" className="btn" onClick={() => quick({ status: 'done' }, t('status.done'))}>✓ {t('task.markDone')}</button>
          )}
          <button type="button" className="btn" onClick={closeDrawer}>{t('common.cancel')}</button>
          <button type="button" className="btn btn-primary" disabled={saving} onClick={() => save()}>{t('common.save')}</button>
        </footer>
      </aside>
    </div>
  );
}
