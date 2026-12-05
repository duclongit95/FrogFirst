import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import PageHeader from '../components/PageHeader.jsx';
import ClaudeCheck from '../components/ClaudeCheck.jsx';
import AiButtons, { AiChip, aiName } from '../components/AiButtons.jsx';
import { api } from '../lib/api.js';
import { useLoad, useInterval, useNow } from '../lib/hooks.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { useSettings } from '../lib/settings.jsx';
import { fmtClock } from '../lib/format.js';

const TABS = ['new', 'saved', 'converted', 'dismissed'];

function Profile() {
  const { t } = useI18n();
  const { settings, update } = useSettings();
  const { toast } = useUI();
  const [text, setText] = useState(null);
  const [capital, setCapital] = useState(null);
  useEffect(() => {
    if (settings && text === null) { setText(settings.ideaProfile || ''); setCapital(settings.ideaCapital || ''); }
  }, [settings, text]);
  if (text === null) return null;
  const save = async () => { try { await update({ ideaProfile: text, ideaCapital: capital }); toast(t('common.saved'), 'success'); } catch (e) { toast(e.message, 'error'); } };
  const toggle = (k) => (e) => update({ [k]: e.target.checked }).catch((err) => toast(err.message, 'error'));
  const dirty = text !== (settings.ideaProfile || '') || capital !== (settings.ideaCapital || '');
  return (
    <section className="card">
      <h3 style={{ marginBottom: 6 }}>{t('ideas.profileTitle')}</h3>
      <textarea className="textarea" rows={4} value={text} onChange={(e) => setText(e.target.value)} placeholder={t('ideas.profilePh')} />
      <h3 style={{ margin: '12px 0 4px' }}>{t('ideas.constraints')}</h3>
      <label className="check-line" style={{ marginTop: 4 }}><input type="checkbox" className="check" checked={settings.ideaComputerOnly !== false} onChange={toggle('ideaComputerOnly')} /> 💻 {t('ideas.computerOnly')}</label>
      <label className="check-line" style={{ marginTop: 4 }}><input type="checkbox" className="check" checked={settings.ideaAnonymous !== false} onChange={toggle('ideaAnonymous')} /> 🕶 {t('ideas.anonymous')}</label>
      {settings.ideaAnonymous !== false && <p className="faint" style={{ margin: '2px 0 0 26px', fontSize: 12 }}>{t('ideas.legalNote')}</p>}
      <label className="field" style={{ marginTop: 8 }}><span>💵 {t('ideas.capital')}</span>
        <input className="input" value={capital} onChange={(e) => setCapital(e.target.value)} placeholder={t('ideas.capitalPh')} /></label>
      <div className="btn-row" style={{ marginTop: 8 }}><button type="button" className="btn btn-sm" disabled={!dirty} onClick={save}>{t('ideas.saveProfile')}</button></div>
    </section>
  );
}

function IdeaCard({ idea, onChange }) {
  const { t } = useI18n();
  const { toast, confirm, refresh } = useUI();
  const navigate = useNavigate();
  const setStatus = async (status) => { try { await api.patch(`/ideas/${idea._id}`, { status }); onChange(); } catch (e) { toast(e.message, 'error'); } };
  const convert = async () => {
    if (!(await confirm(t('ideas.convertConfirm', { title: idea.title, n: idea.firstSteps.length }), { okLabel: t('ideas.convert') }))) return;
    try { const r = await api.post(`/ideas/${idea._id}/convert`); toast(t('ideas.converted', { n: r.tasks }), 'success'); refresh(); onChange(); } catch (e) { toast(e.message, 'error'); }
  };
  const remove = async () => { try { await api.del(`/ideas/${idea._id}`); onChange(); } catch (e) { toast(e.message, 'error'); } };
  return (
    <article className={`card idea-card pot-${idea.potential} is-${idea.status}`}>
      <div className="idea-top">
        <h3>{idea.title}</h3>
        <AiChip agent={idea.agent} />
        <span className={`chip pot-chip pot-${idea.potential}`}>{t(`ideas.potential.${idea.potential}`)}</span>
      </div>
      <div className="idea-meta">
        <span className="chip">{t(`ideas.effort.${idea.effort}`)}</span>
        {idea.hoursPerWeek ? <span className="chip">⏳ {t('ideas.hours', { h: idea.hoursPerWeek })}</span> : null}
        {idea.timeToFirstRevenue && <span className="chip">💰 {t('ideas.firstRevenue', { t: idea.timeToFirstRevenue })}</span>}
        {idea.startupCost && <span className="chip">💵 {t('ideas.cost', { c: idea.startupCost })}</span>}
      </div>
      {idea.pitch && <p className="idea-pitch">{idea.pitch}</p>}
      {idea.fit && <p className="idea-line"><b>{t('ideas.fit')}:</b> {idea.fit}</p>}
      {idea.revenueModel && <p className="idea-line"><b>{t('ideas.revenue')}:</b> {idea.revenueModel}</p>}
      {idea.anonymity && <p className="idea-line idea-anon"><b>🕶 {t('ideas.anonymity')}:</b> {idea.anonymity}</p>}
      {idea.firstSteps.length > 0 && (
        <div className="idea-line"><b>{t('ideas.steps')}:</b><ol>{idea.firstSteps.map((s) => <li key={s}>{s}</li>)}</ol></div>
      )}
      {idea.risks.length > 0 && <p className="idea-line faint">⚠ {idea.risks.join(' · ')}</p>}
      <div className="btn-row idea-actions">
        {idea.status === 'converted' ? (
          <button type="button" className="btn btn-sm" onClick={() => navigate('/goals')}>🎯 {t('ideas.openGoal')}{idea.goal?.title ? `: ${idea.goal.title}` : ''}</button>
        ) : (
          <>
            <button type="button" className="btn btn-sm btn-primary" onClick={convert}>{t('ideas.convert')}</button>
            {idea.status === 'saved'
              ? <button type="button" className="btn btn-sm" onClick={() => setStatus('new')}>{t('ideas.unsave')}</button>
              : idea.status !== 'dismissed' && <button type="button" className="btn btn-sm" onClick={() => setStatus('saved')}>{t('ideas.save')}</button>}
            {idea.status === 'dismissed'
              ? <><button type="button" className="btn btn-sm" onClick={() => setStatus('new')}>{t('ideas.restore')}</button>
                <button type="button" className="btn btn-sm btn-danger" onClick={remove}>{t('ideas.delete')}</button></>
              : <button type="button" className="btn btn-sm" onClick={() => setStatus('dismissed')}>{t('ideas.dismiss')}</button>}
          </>
        )}
      </div>
    </article>
  );
}

export default function IdeasPage() {
  const { t } = useI18n();
  const { toast } = useUI();
  const now = useNow(1000);
  const [tab, setTab] = useState('new');
  const [focus, setFocus] = useState('');
  const [count, setCount] = useState(5);
  const [raw, setRaw] = useState(null);
  const { data: run, setData: setRun, reload: reloadRun } = useLoad(() => api.get('/ideas/runs/latest'));
  const { data: ideas, reload: reloadIdeas } = useLoad(() => api.get(`/ideas?status=${tab}`), [tab]);
  const { data: counts, reload: reloadCounts } = useLoad(() => api.get('/ideas/counts'));
  const generating = run?.status === 'generating';
  const reloadAll = () => { reloadIdeas(); reloadCounts(); };

  useInterval(async () => {
    const r = await api.get('/ideas/runs/latest').catch(() => null);
    if (r) { setRun(r); if (r.status !== 'generating') { setTab('new'); reloadAll(); } }
  }, generating ? 3000 : null);

  const ask = async (agent) => {
    setRaw(null);
    try { setRun(await api.post('/ideas/generate', { focus, count, agent })); } catch (e) { toast(e.message, 'error'); }
  };
  const cancel = async () => { try { setRun(await api.post(`/ideas/runs/${run._id}/cancel`)); } catch (e) { toast(e.message, 'error'); } };
  const showRaw = async () => { try { setRaw((await api.get(`/ideas/runs/${run._id}/raw`)).raw || '(empty)'); } catch (e) { toast(e.message, 'error'); } };

  return (
    <>
      <PageHeader pageKey="ideas" />
      <div className="grid ideas-layout">
        <Profile />
        <section className="card card-ai">
          <div className="ideas-ask">
            <input className="input" value={focus} onChange={(e) => setFocus(e.target.value)} placeholder={t('ideas.focusPh')} disabled={generating} />
            <label className="field" style={{ flexDirection: 'row', alignItems: 'center', gap: 6 }}><span>{t('ideas.count')}</span>
              <select className="select" style={{ width: 70 }} value={count} onChange={(e) => setCount(Number(e.target.value))} disabled={generating}>
                {[3, 5, 8, 10].map((n) => <option key={n}>{n}</option>)}
              </select></label>
          </div>
          <AiButtons labelKey="ideas.ask" onRun={ask} disabled={generating} className="ideas-ai-buttons" />
          {generating && (
            <div className="plan-box-generating"><span className="spinner" />
              {t('ideas.generating', { ai: aiName(t, run.agent), s: fmtClock((now - new Date(run.startedAt || run.createdAt).getTime()) / 1000) })}
              <button type="button" className="btn btn-sm" onClick={cancel}>{t('ideas.cancel')}</button></div>
          )}
          {run?.status === 'failed' && (
            <div className="plan-box-failed" style={{ marginTop: 10 }}>
              <b>{t('ideas.failed')}</b>
              <pre className="run-error">{run.error}{run.hint ? `\n\n${run.hint}` : ''}</pre>
              <div className="btn-row">
                <button type="button" className="btn btn-sm" onClick={raw ? () => setRaw(null) : showRaw}>{raw ? '▾' : '▸'} {t('ideas.showRaw')}</button>
                <ClaudeCheck small />
                <AiButtons labelKey="ideas.retry" size="btn-sm" onRun={ask} />
              </div>
              {raw && <pre className="run-log">{raw}</pre>}
            </div>
          )}
          <p className="faint" style={{ margin: '8px 0 0', fontSize: 12.5 }}>{t('ideas.note')}</p>
        </section>
      </div>

      <div className="seg" style={{ margin: '18px 0 12px' }}>
        {TABS.map((k) => (
          <button key={k} type="button" className={`seg-btn ${tab === k ? 'on' : ''}`} onClick={() => setTab(k)}>
            {t(`ideas.tabs.${k}`)}{counts?.[k] ? ` (${counts[k]})` : ''}
          </button>
        ))}
      </div>
      {!ideas ? <p className="muted">{t('common.loading')}</p> : ideas.length === 0 ? <div className="card empty">{t('ideas.empty')}</div> : (
        <div className="idea-grid">{ideas.map((i) => <IdeaCard key={i._id} idea={i} onChange={() => { reloadAll(); reloadRun(); }} />)}</div>
      )}
    </>
  );
}
