import { useRef, useState } from 'react';
import PageHeader from '../components/PageHeader.jsx';
import { AbcdeBadge } from '../components/Badges.jsx';
import { api } from '../lib/api.js';
import { useLoad, useNow } from '../lib/hooks.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { compareTasks } from '../lib/sort.js';
import { addDays, fmtDate, fmtMin, weekStart, ymd } from '../lib/format.js';
import { DAY_END, DAY_START, SLOT, blockDuration, blockGeometry, dropBlock, hmToMin, layoutDay, nowOffset } from '../lib/calendar.js';

const SLOT_H = 24; // px per 30 minutes
const SLOTS = (DAY_END - DAY_START) / SLOT;
const MIME = 'application/x-frogfirst-task';
let drag = null; // { id, duration, grabSlots } – dataTransfer is unreadable during dragover

export default function WeekPage() {
  const { t, lang } = useI18n();
  const { openTask, refresh, toast } = useUI();
  const [start, setStart] = useState(() => weekStart());
  const [hover, setHover] = useState(null); // { day, start, end } preview
  const [overList, setOverList] = useState(false);
  const { data, setData } = useLoad(() => api.get('/tasks?status=all'));
  const now = useNow(60000);
  const gridRef = useRef(null);

  const days = Array.from({ length: 7 }, (_, i) => addDays(start, i));
  const all = (data || []).filter((tk) => tk.status !== 'archived');
  const inWeek = all.filter((tk) => tk.plannedDate && tk.plannedDate >= days[0] && tk.plannedDate <= days[6]);
  const unscheduled = all.filter((tk) => !tk.parent && !tk.plannedDate && tk.status !== 'done').sort(compareTasks);
  const today = ymd(new Date(now));

  const save = async (id, patch) => {
    setData(all.map((tk) => (tk._id === id ? { ...tk, ...patch } : tk))); // optimistic
    try { await api.patch(`/tasks/${id}`, patch); refresh(); } catch (err) { toast(err.message, 'error'); refresh(); }
  };

  const startDrag = (e, task, grabSlots = 0) => {
    const tb = task.timeBlock;
    const duration = tb ? Math.max(SLOT, hmToMin(tb.end) - hmToMin(tb.start)) : blockDuration(task.estimateMin);
    drag = { id: task._id, duration, grabSlots };
    e.dataTransfer.setData(MIME, task._id);
    e.dataTransfer.setData('text/plain', task.title);
    e.dataTransfer.effectAllowed = 'move';
  };
  const endDrag = () => { drag = null; setHover(null); setOverList(false); };

  const slotAt = (e) => {
    const rect = e.currentTarget.getBoundingClientRect();
    const slot = Math.floor((e.clientY - rect.top) / SLOT_H) - (drag?.grabSlots || 0);
    return DAY_START + Math.max(0, Math.min(SLOTS - 1, slot)) * SLOT;
  };
  const onDayOver = (day) => (e) => {
    if (!drag) return;
    e.preventDefault();
    const b = dropBlock(slotAt(e), drag.duration);
    if (!hover || hover.day !== day || hover.start !== b.start || hover.end !== b.end) setHover({ day, ...b });
  };
  const onDayDrop = (day) => (e) => {
    e.preventDefault();
    if (!drag) return;
    const b = dropBlock(slotAt(e), drag.duration);
    const { id } = drag;
    endDrag();
    save(id, { plannedDate: day, timeBlock: b });
  };
  const onAllDayDrop = (day) => (e) => { e.preventDefault(); if (!drag) return; const { id } = drag; endDrag(); save(id, { plannedDate: day, timeBlock: null }); };
  const onListDrop = (e) => { e.preventDefault(); if (!drag) return; const { id } = drag; endDrag(); save(id, { plannedDate: null, timeBlock: null }); };

  const hours = Array.from({ length: SLOTS / 2 + 1 }, (_, i) => DAY_START / 60 + i);
  const nowTop = nowOffset(new Date(now));
  const dayNames = t('reports.days');

  return (
    <>
      <PageHeader pageKey="week">
        <button type="button" className="btn" onClick={() => setStart(addDays(start, -7))}>‹</button>
        <span className="chip" style={{ alignSelf: 'center' }}>{fmtDate(days[0], lang)} – {fmtDate(days[6], lang)}</span>
        <button type="button" className="btn" onClick={() => setStart(addDays(start, 7))}>›</button>
        <button type="button" className="btn" onClick={() => setStart(weekStart())}>{t('common.today')}</button>
      </PageHeader>
      <div className="week-layout">
        <div className="week-wrap card" ref={gridRef}>
          <div className="week-head">
            <div className="week-gutter" />
            {days.map((d, i) => (
              <div key={d} className={`week-dayname ${d === today ? 'is-today' : ''}`}>
                <b>{dayNames[i]}</b> <span>{fmtDate(d, lang)}</span>
                <span className="faint week-daytotal">{fmtMin(inWeek.filter((tk) => tk.plannedDate === d && tk.timeBlock).reduce((s, tk) => s + (hmToMin(tk.timeBlock.end) - hmToMin(tk.timeBlock.start)), 0))}</span>
              </div>
            ))}
          </div>
          <div className="week-allday">
            <div className="week-gutter faint">{t('week.allDay')}</div>
            {days.map((d) => (
              <div key={d} className={`week-allday-cell ${d === today ? 'is-today' : ''}`} onDragOver={(e) => { if (drag) e.preventDefault(); }} onDrop={onAllDayDrop(d)}>
                {inWeek.filter((tk) => tk.plannedDate === d && !tk.timeBlock).sort(compareTasks).map((tk) => (
                  <div key={tk._id} className={`allday-chip abc-${tk.abcde || 'none'} ${tk.frogDate === d ? 'is-frog' : ''} ${tk.status === 'done' ? 'is-done' : ''}`}
                    draggable onDragStart={(e) => startDrag(e, tk)} onDragEnd={endDrag} onClick={() => openTask(tk._id)} title={tk.title}>
                    {tk.frogDate === d && '🐸 '}{tk.title}
                  </div>
                ))}
              </div>
            ))}
          </div>
          <div className="week-body" style={{ height: SLOTS * SLOT_H }}>
            <div className="week-gutter week-hours">
              {hours.map((h) => <div key={h} className="week-hour" style={{ top: (h * 60 - DAY_START) / SLOT * SLOT_H }}>{String(h).padStart(2, '0')}:00</div>)}
            </div>
            {days.map((d) => {
              const blocks = layoutDay(inWeek.filter((tk) => tk.plannedDate === d && tk.timeBlock).map((tk) => ({ ...tk, start: tk.timeBlock.start, end: tk.timeBlock.end })));
              return (
                <div key={d} className={`week-day ${d === today ? 'is-today' : ''}`} onDragOver={onDayOver(d)} onDrop={onDayDrop(d)}
                  onDragLeave={(e) => { if (!e.currentTarget.contains(e.relatedTarget)) setHover(null); }}>
                  {blocks.map((b) => {
                    const g = blockGeometry(b);
                    if (!g) return null;
                    const short = g.height <= 1;
                    return (
                      <div key={b._id} className={`week-block abc-${b.abcde || 'none'} ${b.frogDate === d ? 'is-frog' : ''} ${b.status === 'done' ? 'is-done' : ''} ${short ? 'is-short' : ''}`}
                        style={{ top: g.top * SLOT_H, height: g.height * SLOT_H - 2, left: `calc(${(b.lane / b.lanes) * 100}% + 2px)`, width: `calc(${100 / b.lanes}% - 4px)` }}
                        draggable onDragEnd={endDrag}
                        onDragStart={(e) => { const r = e.currentTarget.getBoundingClientRect(); startDrag(e, b, Math.floor((e.clientY - r.top) / SLOT_H)); }}
                        onClick={() => openTask(b._id)} title={`${b.timeBlock.start}–${b.timeBlock.end} ${b.title}`}>
                        {short ? (
                          <div className="wb-line"><span className="wb-time">{b.timeBlock.start}</span> {b.frogDate === d && '🐸'}{b.title}</div>
                        ) : (
                          <>
                            <div className="wb-time">{b.timeBlock.start}–{b.timeBlock.end} {b.abcde && <AbcdeBadge value={b.abcde} rank={b.abcdeRank} />}</div>
                            <div className="wb-title">{b.frogDate === d && '🐸 '}{b.title}</div>
                          </>
                        )}
                      </div>
                    );
                  })}
                  {hover?.day === d && (() => {
                    const g = blockGeometry({ startMin: hmToMin(hover.start), endMin: hmToMin(hover.end) });
                    return g && <div className="week-ghost" style={{ top: g.top * SLOT_H, height: g.height * SLOT_H - 2 }}>{hover.start}–{hover.end}</div>;
                  })()}
                  {d === today && nowTop != null && <div className="week-now" style={{ top: nowTop * SLOT_H }} />}
                </div>
              );
            })}
          </div>
        </div>
        <aside className={`card week-unscheduled ${overList ? 'is-over' : ''}`}
          onDragOver={(e) => { if (drag) { e.preventDefault(); setOverList(true); } }} onDragLeave={() => setOverList(false)} onDrop={onListDrop}>
          <h3>{t('week.unscheduled')} <span className="faint">({unscheduled.length})</span></h3>
          <p className="faint" style={{ fontSize: 12.5, margin: '4px 0 8px' }}>{t('week.hint')}</p>
          {unscheduled.map((tk) => (
            <div key={tk._id} className={`unsched-item abc-${tk.abcde || 'none'}`} draggable onDragStart={(e) => startDrag(e, tk)} onDragEnd={endDrag} onClick={() => openTask(tk._id)}>
              <AbcdeBadge value={tk.abcde} rank={tk.abcdeRank} />
              <span className="unsched-title">{tk.title}{tk.top20 && <span className="star">★</span>}</span>
              <span className="faint">{fmtMin(blockDuration(tk.estimateMin))}</span>
            </div>
          ))}
        </aside>
      </div>
    </>
  );
}
