import { useEffect, useState } from 'react';
import { api } from '../lib/api.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { useLoad, useInterval, useNow } from '../lib/hooks.js';
import { AbcdeBadge } from './Badges.jsx';
import ClaudeCheck from './ClaudeCheck.jsx';
import AiButtons, { AiChip, aiName } from './AiButtons.jsx';
import { fmtClock, fmtMin } from '../lib/format.js';
import { useSettings } from '../lib/settings.jsx';

function Ask({ date, onCreated, defaultNote = '' }) {
  const { t } = useI18n();
  const { toast } = useUI();
  const [note, setNote] = useState(defaultNote);
  const [busy, setBusy] = useState(false);
  const ask = async (agent) => {
    setBusy(true);
    try { onCreated(await api.post('/ai-plan', { date, note, agent })); } catch (err) { toast(err.message, 'error'); } finally { setBusy(false); }
  };
  return (
    <div className="plan-ask">
      <textarea className="textarea" rows={2} value={note} onChange={(e) => setNote(e.target.value)} placeholder={t('plan.notePh')} />
      <AiButtons labelKey="plan.ask" onRun={ask} disabled={busy} className="ai-buttons-col" />
    </div>
  );
}

function TaskName({ plan, id }) {
  const { openTask } = useUI();
  const info = plan.plan?.tasks?.[id];
  return <button type="button" className="link" onClick={() => openTask(id)}>{info?.title || '…'}</button>;
}

function PlanDetails({ doc }) {
  const { t } = useI18n();
  const { settings } = useSettings();
  const p = doc.plan;
  const [picked, setPicked] = useState(() => new Set());
  return { picked, setPicked, view: (
    <div className="plan-body">
      {p.summary && <p className="plan-summary">{p.summary}</p>}
      {p.frog && (
        <div className="plan-frog">🐸 <b><TaskName plan={doc} id={p.frog.task} /></b>{p.frog.reason && <span className="muted"> — {p.frog.reason}</span>}</div>
      )}
      <div className="plan-section">
        <div className="section-head"><h3>{t('plan.schedule')}</h3>
          <span className={`chip ${p.totalMinutes > (settings?.aiPlanCapacityMin || 360) ? 'chip-danger' : ''}`} style={{ marginLeft: 'auto' }}>
            {t('plan.total', { min: fmtMin(p.totalMinutes) })}{p.totalMinutes > (settings?.aiPlanCapacityMin || 360) ? ` · ${t('plan.overCapacity', { cap: fmtMin(settings?.aiPlanCapacityMin || 360) })}` : ''}
          </span></div>
        {p.schedule.length === 0 ? <p className="faint">{t('plan.none')}</p> : (
          <div className="plan-schedule">
            {p.schedule.map((s) => (
              <div key={s.task} className={`plan-slot ${p.frog?.task === s.task ? 'is-frog' : ''}`}>
                <span className="mono plan-time">{s.start}–{s.end}</span>
                <AbcdeBadge value={s.abcde} rank={s.rank} />
                <div className="plan-slot-main">
                  <div>{p.frog?.task === s.task && '🐸 '}<TaskName plan={doc} id={s.task} /> {s.pomodoros > 0 && <span className="faint">{'🍅'.repeat(Math.min(s.pomodoros, 8))}</span>}
                    {s.autoAdded && <span className="chip" style={{ marginLeft: 6 }}>{t('plan.autoAdded')}</span>}</div>
                  {s.reason && <div className="faint plan-reason">{s.reason}</div>}
                </div>
              </div>
            ))}
          </div>
        )}
      </div>
      <div className="grid grid-3 plan-cols">
        {['delegate', 'defer', 'eliminate'].map((k) => (
          <div key={k} className="plan-col">
            <h3>{t(`plan.${k}`)}</h3>
            {p[k].length === 0 ? <p className="faint">{t('plan.none')}</p> : p[k].map((x) => (
              <div key={x.task} className="plan-item"><TaskName plan={doc} id={x.task} />{x.agent && <span className="chip">{x.agent}</span>}
                {x.reason && <div className="faint plan-reason">{x.reason}</div>}</div>
            ))}
          </div>
        ))}
      </div>
      {p.goals.length > 0 && (
        <div className="plan-section"><h3>{t('plan.goals')}</h3>
          {p.goals.map((g) => <div key={g.goal} className="plan-item"><span className={`goal-st st-${g.status}`}>{t(`plan.status.${g.status}`)}</span> <GoalName id={g.goal} /> <span className="muted">{g.comment}</span></div>)}
        </div>
      )}
      <div className="grid grid-2">
        {p.risks.length > 0 && <div className="plan-section"><h3>{t('plan.risks')}</h3><ul>{p.risks.map((r) => <li key={r}>{r}</li>)}</ul></div>}
        {p.tips.length > 0 && <div className="plan-section"><h3>{t('plan.tips')}</h3><ul>{p.tips.map((r) => <li key={r}>{r}</li>)}</ul></div>}
      </div>
      {p.newTasks.length > 0 && (
        <div className="plan-section"><h3>{t('plan.newTasks')}</h3>
          {p.newTasks.map((n, i) => (
            <label key={n.title} className="check-line" style={{ marginTop: 4 }}>
              {doc.status === 'ready' && <input type="checkbox" className="check" checked={picked.has(i)} onChange={(e) => setPicked((s) => { const x = new Set(s); if (e.target.checked) x.add(i); else x.delete(i); return x; })} />}
              <AbcdeBadge value={n.abcde} /> <span>{n.title}</span> <span className="faint">· {fmtMin(n.estimateMin)}{n.reason ? ` · ${n.reason}` : ''}</span>
            </label>
          ))}
        </div>
      )}
    </div>
  ) };
}

let goalCache = null;
function GoalName({ id }) {
  const [name, setName] = useState(goalCache?.get(id)?.title || '');
  useEffect(() => {
    if (name) return;
    api.get('/goals').then((gs) => { goalCache = new Map(gs.map((g) => [g._id, g])); setName(goalCache.get(id)?.title || '—'); }).catch(() => {});
  }, [id]); // eslint-disable-line react-hooks/exhaustive-deps
  return <b>{name || '…'}</b>;
}

function ReadyPlan({ doc, onChange }) {
  const { t, lang } = useI18n();
  const { toast, refresh } = useUI();
  const details = PlanDetails({ doc });
  const [regen, setRegen] = useState(false);
  const [feedback, setFeedback] = useState('');
  const [open, setOpen] = useState(doc.status !== 'accepted');
  const accept = async () => {
    try {
      const r = await api.post(`/ai-plan/${doc._id}/accept`, { newTasks: [...details.picked] });
      toast(t('plan.applied', { n: r.created }), 'success'); onChange(r.plan); refresh();
    } catch (err) { toast(err.message, 'error'); }
  };
  const regenerate = async (agent) => {
    try { onChange(await api.post(`/ai-plan/${doc._id}/regenerate`, { feedback, agent })); setRegen(false); setFeedback(''); } catch (err) { toast(err.message, 'error'); }
  };
  if (doc.status === 'accepted' && !open) {
    return (
      <div className="plan-accepted">
        <span>{t('plan.accepted', { t: new Date(doc.acceptedAt).toLocaleTimeString(lang === 'vi' ? 'vi-VN' : 'en-GB', { hour: '2-digit', minute: '2-digit' }) })}</span>
        {doc.plan?.frog && <span>· 🐸 <TaskName plan={doc} id={doc.plan.frog.task} /></span>}
        <span style={{ flex: 1 }} />
        <button type="button" className="btn btn-sm" onClick={() => setOpen(true)}>{t('plan.details')}</button>
        <button type="button" className="btn btn-sm" onClick={() => setRegen(true) || setOpen(true)}>{t('plan.remake')}</button>
      </div>
    );
  }
  return (
    <>
      {details.view}
      {regen ? (
        <div className="plan-regen">
          <textarea className="textarea" rows={2} autoFocus value={feedback} onChange={(e) => setFeedback(e.target.value)} placeholder={t('plan.feedbackPh')} />
          <div className="btn-row" style={{ marginTop: 6 }}>
            <AiButtons labelKey="plan.send" onRun={regenerate} />
            <button type="button" className="btn" onClick={() => setRegen(false)}>{t('common.cancel')}</button>
          </div>
        </div>
      ) : (
        <div className="btn-row">
          {doc.status === 'ready' && <button type="button" className="btn btn-primary" onClick={accept}>{t('plan.accept')}</button>}
          <button type="button" className="btn" onClick={() => setRegen(true)}>{t('plan.regenerate')}</button>
          {doc.status === 'accepted' && <button type="button" className="btn" onClick={() => setOpen(false)}>{t('plan.hide')}</button>}
        </div>
      )}
    </>
  );
}

export default function AiPlanCard({ date }) {
  const { t } = useI18n();
  const { toast } = useUI();
  const now = useNow(1000);
  const { data, setData, reload } = useLoad(() => api.get(`/ai-plan?date=${date}`), [date]);
  const [showRaw, setShowRaw] = useState(null);
  const doc = data?.plan;
  const generating = doc?.status === 'generating';
  useInterval(reload, generating ? 3000 : null);

  const setDoc = (plan) => { setData({ ...data, plan, versions: [plan, ...(data?.versions || []).filter((v) => v._id !== plan._id)] }); reload(); };
  const cancel = async () => { try { setDoc(await api.post(`/ai-plan/${doc._id}/cancel`)); } catch (err) { toast(err.message, 'error'); } };
  const switchVersion = async (id) => { try { setData({ ...data, plan: await api.get(`/ai-plan/${id}`) }); } catch (err) { toast(err.message, 'error'); } };
  const loadRaw = async () => { try { setShowRaw(await api.get(`/ai-plan/${doc._id}/raw`)); } catch (err) { toast(err.message, 'error'); } };

  return (
    <section className="card card-ai plan-card">
      <div className="section-head">
        <h2>{t('plan.title')}</h2>
        {doc && <span className={`run-status plan-${doc.status}`}>{t(`plan.st.${doc.status}`)}</span>}
        {doc && <AiChip agent={doc.agent} />}
        {data?.versions?.length > 1 && (
          <select className="select" style={{ marginLeft: 'auto', width: 'auto' }} value={doc?._id} onChange={(e) => switchVersion(e.target.value)}>
            {data.versions.map((v) => <option key={v._id} value={v._id}>{t('plan.version', { v: v.version })} · {t(`plan.st.${v.status}`)}</option>)}
          </select>
        )}
      </div>

      {!data && <p className="muted">{t('common.loading')}</p>}
      {data && (!doc || doc.status === 'cancelled' || doc.status === 'superseded') && <Ask date={date} onCreated={setDoc} defaultNote={doc?.note} />}

      {generating && (
        <div className="plan-box-generating">
          <span className="spinner" />
          <span>{t('plan.generating', { ai: aiName(t, doc.agent), s: fmtClock((now - new Date(doc.startedAt || doc.createdAt).getTime()) / 1000) })}</span>
          <button type="button" className="btn btn-sm" onClick={cancel}>{t('plan.cancel')}</button>
        </div>
      )}

      {doc?.status === 'failed' && (
        <div className="plan-box-failed">
          <b>{t('plan.failed')}</b>
          <pre className="run-error">{doc.error}{doc.hint ? `\n\n${doc.hint}` : ''}</pre>
          <div className="btn-row">
            <button type="button" className="btn btn-sm" onClick={showRaw ? () => setShowRaw(null) : loadRaw}>{showRaw ? '▾' : '▸'} {t('plan.showRaw')}</button>
            <ClaudeCheck small />
            <AiButtons labelKey="plan.retry" size="btn-sm" onRun={async (agent) => { try { setDoc(await api.post('/ai-plan', { date, note: doc.note, agent })); } catch (err) { toast(err.message, 'error'); } }} />
          </div>
          {showRaw && <pre className="run-log">{showRaw.raw || '(empty)'}</pre>}
        </div>
      )}

      {doc && ['ready', 'accepted'].includes(doc.status) && doc.plan && <ReadyPlan key={doc._id + doc.status} doc={doc} onChange={setDoc} />}
    </section>
  );
}
