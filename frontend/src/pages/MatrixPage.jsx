import { useState } from 'react';
import PageHeader from '../components/PageHeader.jsx';
import TaskRow from '../components/TaskRow.jsx';
import { api } from '../lib/api.js';
import { useLoad } from '../lib/hooks.js';
import { useGoals } from '../lib/useGoals.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { QUADRANTS, patchTask } from '../lib/tasks.js';
import { compareTasks } from '../lib/sort.js';
import { idOf } from '../lib/format.js';

export default function MatrixPage() {
  const { t } = useI18n();
  const { refresh, toast } = useUI();
  const { byId } = useGoals();
  const { data } = useLoad(() => api.get('/tasks?status=open'));
  const [over, setOver] = useState(null);
  const tasks = (data || []).filter((tk) => !tk.parent);

  const act = async (fn) => { try { await fn(); refresh(); } catch (e) { toast(e.message, 'error'); } };
  const onDrop = (q) => (e) => {
    e.preventDefault();
    setOver(null);
    const id = e.dataTransfer.getData('text/task-id');
    const task = tasks.find((x) => x._id === id);
    if (!task || task.effectiveQuadrant === q) return;
    // dropping onto the suggested quadrant clears the override
    act(() => patchTask(id, { quadrant: task.suggestedQuadrant === q ? null : q }));
  };

  return (
    <>
      <PageHeader pageKey="matrix" />
      <div className="matrix">
        {QUADRANTS.map((q) => {
          const list = tasks.filter((tk) => tk.effectiveQuadrant === q).sort(compareTasks);
          return (
            <section key={q} className={`quad quad-${q} ${over === q ? 'is-over' : ''}`}
              onDragOver={(e) => { e.preventDefault(); setOver(q); }} onDragLeave={() => setOver(null)} onDrop={onDrop(q)}>
              <header className="quad-head">
                <span className={`badge badge-${q}`}>{q}</span>
                <div><b>{t(`quadrant.${q}s`)}</b><div className="faint">{t(`quadrant.${q}`)}</div></div>
                <span className="faint" style={{ marginLeft: 'auto' }}>{list.length}</span>
              </header>
              <div className="quad-list">
                {list.length === 0 && <div className="faint quad-empty">{t('matrix.empty')}</div>}
                {list.map((tk) => (
                  <TaskRow key={tk._id} task={tk} goal={byId.get(idOf(tk.goal))} compact draggable
                    onDragStart={(e) => { e.dataTransfer.setData('text/task-id', tk._id); e.dataTransfer.effectAllowed = 'move'; }}
                    actions={(
                      <>
                        {tk.quadrant && (
                          <button type="button" className="icon-btn" title={t('quadrant.resetAuto')} onClick={() => act(() => patchTask(tk._id, { quadrant: null }))}>↺</button>
                        )}
                        {q === 'Q3' && <button type="button" className="icon-btn" disabled title={`${t('matrix.delegateAI')} · ${t('common.phaseSoon', { phase: 4 })}`}>🤖</button>}
                        {q === 'Q4' && <button type="button" className="icon-btn" title={t('matrix.archive')} onClick={() => act(() => patchTask(tk._id, { status: 'archived' }))}>🗄</button>}
                      </>
                    )} />
                ))}
              </div>
            </section>
          );
        })}
      </div>
    </>
  );
}
