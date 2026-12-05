import { useEffect, useRef, useState } from 'react';
import { Modal } from './Dialogs.jsx';
import { api } from '../lib/api.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { useInterval, useNow } from '../lib/hooks.js';
import { fmtClock } from '../lib/format.js';

const ACTIVE = ['queued', 'running', 'handoff'];

export function RunStatus({ status }) {
  const { t } = useI18n();
  return <span className={`run-status run-${status}`}>{t(`ai.st.${status}`)}</span>;
}

export default function RunViewer() {
  const { runId, closeRun, refresh, toast, confirm } = useUI();
  const { t } = useI18n();
  const [run, setRun] = useState(null);
  const [paste, setPaste] = useState('');
  const [showPrompt, setShowPrompt] = useState(false);
  const logRef = useRef(null);
  const stick = useRef(true);
  const now = useNow(1000);

  const load = async () => {
    try {
      const r = await api.get(`/runs/${runId}`);
      setRun((prev) => {
        if (prev && ACTIVE.includes(prev.status) && !ACTIVE.includes(r.status)) refresh();
        return r;
      });
    } catch (err) { toast(err.message, 'error'); }
  };
  useEffect(() => { setRun(null); setPaste(''); setShowPrompt(false); stick.current = true; if (runId) load(); }, [runId]); // eslint-disable-line react-hooks/exhaustive-deps
  useInterval(load, runId && (!run || ACTIVE.includes(run.status)) ? 2000 : null);

  // auto-scroll while the user is at the bottom
  useEffect(() => {
    const el = logRef.current;
    if (el && stick.current) el.scrollTop = el.scrollHeight;
  }, [run?.output]);

  if (!runId) return null;
  const cancel = async () => {
    if (!(await confirm(t('ai.cancel') + '?', { danger: true }))) return;
    try { setRun(await api.post(`/runs/${runId}/cancel`)); refresh(); } catch (err) { toast(err.message, 'error'); }
  };
  const submit = async () => {
    try { setRun(await api.post(`/runs/${runId}/result`, { output: paste })); setPaste(''); refresh(); } catch (err) { toast(err.message, 'error'); }
  };
  const started = run?.startedAt || run?.createdAt;
  const elapsed = started ? ((run.endedAt ? new Date(run.endedAt).getTime() : now) - new Date(started).getTime()) / 1000 : 0;

  return (
    <Modal title={`🤖 ${t('ai.runTitle')}`} onClose={closeRun} width={820}>
      {!run ? <p className="muted">{t('common.loading')}</p> : (
        <div className="run-view">
          <div className="run-head">
            <b>{run.agentName}</b>
            <RunStatus status={run.status} />
            <span className="chip">{run.allowWrite ? t('ai.write') : t('ai.readOnly')}</span>
            <span className="faint">{t('ai.elapsed', { s: fmtClock(elapsed) })}</span>
            {ACTIVE.includes(run.status) && <span className="spinner" aria-hidden />}
            <span style={{ flex: 1 }} />
            {ACTIVE.includes(run.status) && <button type="button" className="btn btn-sm btn-danger" onClick={cancel}>{t('ai.cancel')}</button>}
          </div>
          {run.task && <div className="muted">📋 {run.task.title}</div>}
          {run.workdir && <div className="faint mono" style={{ fontSize: 12 }}>📁 {run.workdir}</div>}

          {run.error && run.status !== 'completed' && (
            <pre className="run-error">{run.error}{run.hint ? `\n\n${run.hint}` : ''}</pre>
          )}

          <div className="field"><span>{t('ai.output')}</span>
            <pre ref={logRef} className="run-log" onScroll={(e) => { const el = e.currentTarget; stick.current = el.scrollHeight - el.scrollTop - el.clientHeight < 40; }}>
              {run.output || t('ai.noOutput')}
            </pre>
          </div>

          {run.status === 'handoff' && (
            <div className="grid" style={{ gap: 8 }}>
              <div className="warn-box" style={{ margin: 0 }}>{t('ai.handoffHelp')}</div>
              <textarea className="textarea" rows={6} value={paste} onChange={(e) => setPaste(e.target.value)} placeholder={t('ai.pasteResult')} />
              <div><button type="button" className="btn btn-primary" disabled={!paste.trim()} onClick={submit}>{t('ai.submitResult')}</button></div>
            </div>
          )}

          <button type="button" className="link faint" onClick={() => setShowPrompt((v) => !v)}>{showPrompt ? '▾' : '▸'} {t('ai.prompt')}</button>
          {showPrompt && <pre className="run-log run-prompt">{run.prompt}</pre>}
        </div>
      )}
    </Modal>
  );
}
