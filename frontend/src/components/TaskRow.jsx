import { AbcdeBadge } from './Badges.jsx';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { useTimer } from '../lib/timer.jsx';
import { fmtDate, fmtMin, isOverdue, ymd } from '../lib/format.js';
import { toggleDone } from '../lib/tasks.js';

/** One task line: done checkbox, ABCDE badge, title, ★ top 20%, 🐸, meta. Click opens the drawer. */
export default function TaskRow({ task, goal, draggable, onDragStart, actions, compact }) {
  const { openTask, refresh, toast } = useUI();
  const { t, lang } = useI18n();
  const { activeTaskId } = useTimer();
  const done = task.status === 'done';
  const onCheck = async (e) => {
    e.stopPropagation();
    try { await toggleDone(task); refresh(); } catch (err) { toast(err.message, 'error'); }
  };
  return (
    <div
      className={`task-row ${done ? 'is-done' : ''} ${task.frogDate === ymd() ? 'is-frog' : ''}`}
      onClick={() => openTask(task._id)}
      draggable={draggable}
      onDragStart={onDragStart}
      role="button"
      tabIndex={0}
      onKeyDown={(e) => { if (e.key === 'Enter') openTask(task._id); }}
    >
      <input type="checkbox" className="check" checked={done} onChange={() => {}} onClick={onCheck} aria-label={t('task.markDone')} />
      <AbcdeBadge value={task.abcde} rank={task.abcdeRank} />
      <div className="task-main">
        <div className="task-title">
          {task.frogDate === ymd() && <span title={t('today.frogTitle')}>🐸 </span>}
          {task.title}
          {task.top20 && <span className="star" title={t('task.top20')}>★</span>}
          {activeTaskId === task._id && <span className="live-dot" title={t('timer.running')} />}
        </div>
        {!compact && (
          <div className="task-meta">
            {goal && <span className="chip" style={{ '--chip': goal.color }}>{goal.title}</span>}
            {task.estimateMin ? <span>⏱ {fmtMin(task.estimateMin)}</span> : null}
            {task.dueDate && <span className={isOverdue(task) ? 'danger' : task.urgent ? 'warn' : ''}>📅 {fmtDate(task.dueDate, lang)}</span>}
            {task.timeBlock && <span>🕘 {task.timeBlock.start}–{task.timeBlock.end}</span>}
            {task.pomodoros > 0 && <span>🍅 {task.pomodoros}</span>}
            {task.status !== 'todo' && task.status !== 'done' && <span className="chip">{t(`status.${task.status}`)}</span>}
          </div>
        )}
      </div>
      {actions && <div className="task-actions" onClick={(e) => e.stopPropagation()}>{actions}</div>}
    </div>
  );
}
