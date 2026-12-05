import { useState } from 'react';
import PageHeader from '../components/PageHeader.jsx';
import { RunStatus } from '../components/RunViewer.jsx';
import { api } from '../lib/api.js';
import { useLoad, useInterval } from '../lib/hooks.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';

function BridgeCard({ status }) {
  const { t, lang } = useI18n();
  if (!status) return null;
  return (
    <section className={`card bridge-card ${status.online ? 'is-online' : 'is-offline'}`}>
      <div className="section-head">
        <span className={`status-dot ${status.online ? 'ok' : 'err'}`} />
        <h2>{t('ai.bridge')}</h2>
        <span className="chip">{status.online ? t('ai.online') : t('ai.offline')}</span>
      </div>
      <div className="kv">
        <span>{t('ai.url')}</span><code>{status.url}</code>
        {status.online && <><span>{t('ai.pid')}</span><code>{status.pid}</code>
          <span>{t('ai.started')}</span><span>{new Date(status.startedAt).toLocaleString(lang === 'vi' ? 'vi-VN' : 'en-GB')}</span>
          <span>Node</span><code>{status.node}</code></>}
      </div>
      {!status.online && (
        <div className="offline-help">
          <p className="faint" style={{ whiteSpace: 'pre-wrap' }}>{status.error}</p>
          <p>{t('ai.offlineHelp')}</p>
          <pre className="cmd">cd ~/Desktop/Projects/FrogFirst{'\n'}./scripts/bridge.sh start</pre>
          <p>{t('ai.offlineAuto')}</p>
          <pre className="cmd">./scripts/bridge.sh install</pre>
        </div>
      )}
    </section>
  );
}

function RootsCard({ online }) {
  const { t } = useI18n();
  const { toast, confirm } = useUI();
  const { data, reload, error } = useLoad(() => (online ? api.get('/ai/roots') : Promise.resolve(null)), [online]);
  const [manual, setManual] = useState('');
  const [picking, setPicking] = useState(false);
  if (!online) return null;
  const add = async (path) => {
    try { await api.post('/ai/roots', { path }); setManual(''); reload(); } catch (e) { toast(e.message, 'error'); }
  };
  const remove = async (path) => {
    if (!(await confirm(`${t('ai.remove')}: ${path}?`))) return;
    try { await api.del(`/ai/roots?path=${encodeURIComponent(path)}`); reload(); } catch (e) { toast(e.message, 'error'); }
  };
  const pick = async () => {
    setPicking(true);
    try { const r = await api.post('/ai/pick-folder'); if (r.path) reload(); else if (r.error) toast(r.error, 'error'); } catch (e) { toast(e.message, 'error'); } finally { setPicking(false); }
  };
  return (
    <section className="card">
      <div className="section-head"><h2>📁 {t('ai.roots')}</h2>
        <button type="button" className="btn btn-sm" style={{ marginLeft: 'auto' }} disabled={picking} onClick={pick}>{picking ? '…' : t('ai.pick')}</button></div>
      <p className="faint" style={{ marginTop: 0 }}>{t('ai.rootsHelp')}</p>
      {error && <div className="error-box card">{error.message}</div>}
      <div className="roots">
        {(data?.roots || []).map((r) => (
          <div key={r.path} className="root-row">
            <code className={r.exists && !r.denied ? '' : 'danger'}>{r.path}</code>
            <span className="chip">{r.source === 'env' ? t('ai.fromEnv') : t('ai.fromUser')}</span>
            {!r.exists && <span className="chip chip-danger">{t('ai.missing')}</span>}
            {r.denied && <span className="chip chip-danger">{r.denied}</span>}
            {r.source === 'user' && <button type="button" className="icon-btn" title={t('ai.remove')} onClick={() => remove(r.path)}>✕</button>}
          </div>
        ))}
      </div>
      <form className="root-add" onSubmit={(e) => { e.preventDefault(); if (manual.trim()) add(manual.trim()); }}>
        <input className="input mono" value={manual} onChange={(e) => setManual(e.target.value)} placeholder="~/Desktop/Projects/my-repo" />
        <button type="submit" className="btn">{t('ai.addManual')}</button>
      </form>
    </section>
  );
}

function AgentCards({ online }) {
  const { t } = useI18n();
  const { toast } = useUI();
  const [rescanning, setRescanning] = useState(false);
  // re-scan on every visit so a CLI installed after the bridge started shows up immediately
  const { data, setData, error } = useLoad(() => (online ? api.get('/ai/agents?rescan=1') : Promise.resolve(null)), [online]);
  if (!online) return null;
  const rescan = async () => {
    setRescanning(true);
    try { setData(await api.get('/ai/agents?rescan=1')); } catch (e) { toast(e.message, 'error'); } finally { setRescanning(false); }
  };
  return (
    <section>
      <div className="section-head"><h2>🤖 {t('ai.agents')}</h2>
        <button type="button" className="btn btn-sm" style={{ marginLeft: 'auto' }} disabled={rescanning} onClick={rescan}>{rescanning ? '…' : t('ai.rescan')}</button></div>
      {error && <div className="error-box card">{error.message}</div>}
      <div className="agent-grid">
        {(data?.agents || []).map((a) => {
          const state = a.available ? 'ready' : a.installed ? 'notUsable' : 'notInstalled';
          return (
            <article key={a.id} className={`card agent-card is-${state}`}>
              <div className="agent-top"><b>{a.name}</b><span className="faint">{a.vendor}</span>
                <span className="chip" style={{ marginLeft: 'auto' }}>{a.mode === 'auto' ? t('ai.auto') : t('ai.handoff')}</span></div>
              <div className={`agent-state state-${state}`}>{state === 'ready' ? `✓ ${t('ai.ready')}` : t(`ai.${state}`)}</div>
              {a.version && <div className="faint mono" style={{ fontSize: 12 }}>{a.version}</div>}
              {a.path && a.kind !== 'server' && <div className="faint mono" style={{ fontSize: 11.5 }}>{a.path}</div>}
              {a.models?.length > 0 && <div className="faint" style={{ fontSize: 12 }}>{a.models.slice(0, 4).join(', ')}</div>}
              {a.note && <p className="agent-note">{a.note}</p>}
              {!a.available && a.install && <pre className="cmd">{a.install}</pre>}
            </article>
          );
        })}
      </div>
    </section>
  );
}

function RecentRuns() {
  const { t, lang } = useI18n();
  const { openRun, openTask } = useUI();
  const { data, reload } = useLoad(() => api.get('/runs?limit=30'));
  useInterval(reload, data?.some((r) => ['queued', 'running', 'handoff'].includes(r.status)) ? 4000 : null);
  return (
    <section className="card">
      <h2 style={{ marginBottom: 10 }}>{t('ai.recentRuns')}</h2>
      {!data?.length ? <div className="empty">{t('ai.noRuns')}</div> : (
        <table className="table">
          <thead><tr><th>{t('ai.when')}</th><th>{t('ai.agent')}</th><th>{t('ai.task')}</th><th>{t('ai.status')}</th><th>{t('ai.workdir')}</th><th /></tr></thead>
          <tbody>
            {data.map((r) => (
              <tr key={r._id}>
                <td className="faint">{new Date(r.createdAt).toLocaleString(lang === 'vi' ? 'vi-VN' : 'en-GB', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' })}</td>
                <td>{r.agentName}</td>
                <td>{r.task ? <button type="button" className="link" onClick={() => openTask(r.task._id)}>{r.task.title}</button> : '—'}</td>
                <td><RunStatus status={r.status} /></td>
                <td className="mono faint" style={{ fontSize: 12 }} title={r.workdir}>{r.workdir?.split('/').filter(Boolean).slice(-2).join('/')}</td>
                <td><button type="button" className="btn btn-sm" onClick={() => openRun(r._id)}>{t('ai.open')}</button></td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </section>
  );
}

export default function AiHubPage() {
  const { data: status, reload } = useLoad(() => api.get('/ai/status'));
  useInterval(reload, 10000);
  const online = !!status?.online;
  return (
    <>
      <PageHeader pageKey="ai" />
      <div className="grid" style={{ gap: 16 }}>
        <div className="grid grid-2" style={{ alignItems: 'start' }}>
          <BridgeCard status={status} />
          <RootsCard online={online} />
        </div>
        <AgentCards online={online} />
        <RecentRuns />
      </div>
    </>
  );
}
