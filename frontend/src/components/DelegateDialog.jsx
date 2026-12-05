import { useEffect, useState } from 'react';
import { Modal } from './Dialogs.jsx';
import { api } from '../lib/api.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { useSettings } from '../lib/settings.jsx';

const needsWorkdir = (a) => a && (a.kind === 'cli' || a.id === 'antigravity');

export default function DelegateDialog() {
  const { delegateTask: task, closeDelegate, openRun, refresh, toast } = useUI();
  const { t } = useI18n();
  const { settings, reload: reloadSettings } = useSettings();
  const [agents, setAgents] = useState(null);
  const [agentId, setAgentId] = useState('');
  const [workdir, setWorkdir] = useState('');
  const [allowWrite, setAllowWrite] = useState(false);
  const [note, setNote] = useState('');
  const [model, setModel] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null); // ApiError
  const [picking, setPicking] = useState(false);

  useEffect(() => {
    if (!task) return;
    setError(null); setNote(''); setAllowWrite(false); setBusy(false);
    setWorkdir(task.workdir || settings?.recentWorkdirs?.[0] || settings?.defaultWorkdir || '');
    setAgents(null);
    api.get('/ai/agents').then((d) => {
      setAgents(d.agents);
      const avail = d.agents.filter((a) => a.available);
      setAgentId((cur) => cur && avail.some((a) => a.id === cur) ? cur : avail[0]?.id || '');
    }).catch((err) => setError(err));
  }, [task]); // eslint-disable-line react-hooks/exhaustive-deps

  if (!task) return null;
  const available = (agents || []).filter((a) => a.available);
  const agent = available.find((a) => a.id === agentId);
  const recents = settings?.recentWorkdirs || [];

  const send = async () => {
    setBusy(true); setError(null);
    try {
      const run = await api.post(`/tasks/${task._id}/delegate`, {
        agentId, workdir: needsWorkdir(agent) ? workdir : '', allowWrite: needsWorkdir(agent) && allowWrite, note, model,
      });
      refresh(); reloadSettings(); closeDelegate(); openRun(run._id);
    } catch (err) { setError(err); } finally { setBusy(false); }
  };
  const allowAndSend = async () => {
    try { await api.post('/ai/roots', { path: error.body.workdir }); await send(); } catch (err) { setError(err); }
  };
  const pick = async () => {
    setPicking(true);
    try {
      const r = await api.post('/ai/pick-folder');
      if (r.path) { setWorkdir(r.path); setError(null); } else if (r.error) toast(r.error, 'error');
    } catch (err) { toast(err.message, 'error'); } finally { setPicking(false); }
  };

  return (
    <Modal title={`🤖 ${t('ai.delegateTitle')}`} onClose={closeDelegate} width={640}>
      <p className="muted" style={{ marginTop: -4 }}><b>{task.title}</b></p>
      {agents === null && !error && <p className="muted">{t('common.loading')}</p>}
      {agents && available.length === 0 && <div className="warn-box">{t('ai.noAgents')}</div>}

      {available.length > 0 && (
        <div className="grid" style={{ gap: 14 }}>
          <div className="field"><span>{t('ai.chooseAgent')}</span>
            <div className="agent-pick">
              {available.map((a) => (
                <label key={a.id} className={`agent-opt ${agentId === a.id ? 'on' : ''}`}>
                  <input type="radio" name="agent" checked={agentId === a.id} onChange={() => setAgentId(a.id)} />
                  <div><b>{a.name}</b> <span className="chip">{a.mode === 'auto' ? t('ai.auto') : t('ai.handoff')}</span>
                    {a.note && <div className="faint" style={{ fontSize: 12.5 }}>{a.note}</div>}</div>
                </label>
              ))}
            </div>
          </div>

          {agent?.models?.length > 0 && (
            <label className="field"><span>{t('ai.model')}</span>
              <select className="select" value={model} onChange={(e) => setModel(e.target.value)}>
                <option value="">{agent.models[0]}</option>
                {agent.models.slice(1).map((m) => <option key={m}>{m}</option>)}
              </select></label>
          )}

          {needsWorkdir(agent) && (
            <div className="field"><span>{t('ai.workdir')}</span>
              <div style={{ display: 'flex', gap: 6 }}>
                <input className="input mono" list="recent-workdirs" value={workdir} onChange={(e) => { setWorkdir(e.target.value); setError(null); }} placeholder="~/Desktop/Projects/…" />
                <datalist id="recent-workdirs">{recents.map((w) => <option key={w} value={w} />)}</datalist>
                <button type="button" className="btn" disabled={picking} onClick={pick}>{picking ? '…' : t('ai.pick')}</button>
              </div>
              {recents.length > 0 && (
                <div className="recent-dirs"><span className="faint">{t('ai.recent')}:</span>
                  {recents.slice(0, 5).map((w) => <button key={w} type="button" className="chip chip-btn mono" title={w} onClick={() => { setWorkdir(w); setError(null); }}>{w.split('/').filter(Boolean).slice(-2).join('/')}</button>)}
                </div>
              )}
            </div>
          )}

          {needsWorkdir(agent) && (
            <label className="check-line" style={{ marginTop: 0 }}>
              <input type="checkbox" className="check" checked={allowWrite} onChange={(e) => setAllowWrite(e.target.checked)} /> {t('ai.allowWrite')}
            </label>
          )}
          {allowWrite && needsWorkdir(agent) && <div className="warn-box" style={{ margin: 0 }}>{t('ai.writeWarn')}</div>}

          <label className="field"><span>{t('ai.extra')}</span>
            <textarea className="textarea" rows={3} value={note} onChange={(e) => setNote(e.target.value)} /></label>
        </div>
      )}

      {error && (error.code === 'outside_roots' ? (
        <div className="warn-box outside-box">
          <div>{t('ai.outside', { workdir: error.body.workdir })}</div>
          {error.body.allowable?.length > 0 && <div className="faint mono" style={{ fontSize: 12 }}>✓ {error.body.allowable.join('  ·  ')}</div>}
          <button type="button" className="btn btn-orange btn-sm" style={{ marginTop: 8 }} onClick={allowAndSend}>{t('ai.allowAndSend')}</button>
        </div>
      ) : (
        <div className="error-box card" style={{ whiteSpace: 'pre-wrap', marginTop: 12 }}>{error.message}{error.body?.install ? `\n${t('ai.install')}: ${error.body.install}` : ''}</div>
      ))}

      <div className="modal-actions">
        <button type="button" className="btn" onClick={closeDelegate}>{t('common.cancel')}</button>
        <button type="button" className="btn btn-primary" disabled={busy || !agent || (needsWorkdir(agent) && !workdir.trim())} onClick={send}>
          {busy ? t('ai.sending') : t('ai.send')}
        </button>
      </div>
    </Modal>
  );
}
