import { useEffect, useRef, useState } from 'react';
import { Modal } from './Dialogs.jsx';
import { api } from '../lib/api.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { useNow } from '../lib/hooks.js';
import { useSettings } from '../lib/settings.jsx';
import { fmtClock, fmtMin } from '../lib/format.js';
import { AbcdeBadge } from './Badges.jsx';
import ClaudeCheck from './ClaudeCheck.jsx';
import AiButtons, { AiChip, aiName } from './AiButtons.jsx';

const FIELDS = ['abcde', 'impact', 'effort', 'estimateMin', 'consequence'];

export default function AssistModal() {
  const { assistTask: task, closeAssist, refresh, toast } = useUI();
  const { t } = useI18n();
  const { settings } = useSettings();
  const [state, setState] = useState(null); // {status, ...}
  const [sel, setSel] = useState({});
  const [steps, setSteps] = useState({});
  const [startedAt, setStartedAt] = useState(Date.now());
  const [agent, setAgent] = useState('claude');
  const pollRef = useRef(null);
  const now = useNow(1000);

  const stop = () => { clearInterval(pollRef.current); pollRef.current = null; };
  const ask = async (ai = agent) => {
    stop();
    setAgent(ai);
    setState({ status: 'starting' }); setStartedAt(Date.now());
    try {
      const { runId } = await api.post(`/tasks/${task._id}/ai-assist`, { agent: ai });
      pollRef.current = setInterval(async () => {
        try {
          const r = await api.get(`/ai-assist/${runId}`);
          if (r.status === 'running') return;
          stop();
          setState(r);
          if (r.status === 'ready') {
            const s = {};
            for (const f of FIELDS) s[f] = r.suggestion[f] != null && r.suggestion[f] !== '' && r.suggestion[f] !== r.current[f];
            setSel(s);
            setSteps(Object.fromEntries(r.suggestion.steps.map((_, i) => [i, true])));
          }
        } catch (err) { stop(); setState({ status: 'failed', error: err.message }); }
      }, 2000);
    } catch (err) { setState({ status: 'failed', error: err.message }); }
  };

  useEffect(() => { if (task) ask(task.__agent || 'claude'); return stop; }, [task?._id, task?.__agent]); // eslint-disable-line react-hooks/exhaustive-deps
  if (!task) return null;

  const apply = async () => {
    const patch = {};
    for (const f of FIELDS) if (sel[f]) patch[f] = state.suggestion[f];
    const chosen = state.suggestion.steps.filter((_, i) => steps[i]);
    if (!Object.keys(patch).length && !chosen.length) { toast(t('assist.nothing'), 'error'); return; }
    try {
      if (Object.keys(patch).length) await api.patch(`/tasks/${task._id}`, patch);
      for (const title of chosen) await api.post('/tasks', { title, parent: task._id, abcde: patch.abcde || task.abcde, estimateMin: settings?.pomodoroWork || 25 });
      toast(t('assist.applied'), 'success'); refresh(); closeAssist();
    } catch (err) { toast(err.message, 'error'); }
  };

  const show = (f, v) => {
    if (v == null || v === '') return <span className="faint">—</span>;
    if (f === 'abcde') return <AbcdeBadge value={v} />;
    if (f === 'estimateMin') return fmtMin(v);
    return String(v);
  };
  const label = { abcde: t('task.abcde'), impact: t('task.impact'), effort: t('task.effort'), estimateMin: t('task.estimate'), consequence: t('task.consequence') };

  return (
    <Modal title={t('assist.title')} onClose={() => { stop(); closeAssist(); }} width={760}>
      <p className="muted" style={{ marginTop: -4 }}><b>{task.title}</b> <AiChip agent={agent} /></p>
      {(!state || state.status === 'starting' || state.status === 'running') && (
        <div className="plan-box-generating"><span className="spinner" /> {t('assist.thinking', { ai: aiName(t, agent), s: fmtClock((now - startedAt) / 1000) })}</div>
      )}
      {state?.status === 'failed' && (
        <div className="plan-box-failed">
          <b>{t('assist.failed')}</b>
          <pre className="run-error">{state.error}{state.hint ? `\n\n${state.hint}` : ''}</pre>
          {state.output && <pre className="run-log">{state.output}</pre>}
          <div className="btn-row"><AiButtons labelKey="assist.askAgain" size="btn-sm" onRun={ask} /></div>
          <ClaudeCheck small />
        </div>
      )}
      {state?.status === 'ready' && (
        <>
          <table className="table assist-table">
            <thead><tr><th /><th>{t('assist.field')}</th><th>{t('assist.current')}</th><th>{t('assist.suggested')}</th></tr></thead>
            <tbody>
              {FIELDS.map((f) => {
                const changed = state.suggestion[f] != null && state.suggestion[f] !== '' && state.suggestion[f] !== state.current[f];
                return (
                  <tr key={f} className={changed ? 'is-changed' : ''}>
                    <td><input type="checkbox" className="check" disabled={state.suggestion[f] == null || state.suggestion[f] === ''} checked={!!sel[f]} onChange={(e) => setSel((s) => ({ ...s, [f]: e.target.checked }))} /></td>
                    <td>{label[f]}</td>
                    <td>{show(f, state.current[f])}</td>
                    <td><b>{show(f, state.suggestion[f])}</b></td>
                  </tr>
                );
              })}
            </tbody>
          </table>
          {state.suggestion.steps.length > 0 && (
            <div className="plan-section"><h3>{t('assist.steps')}</h3>
              {state.suggestion.steps.map((s, i) => (
                <label key={s} className="check-line" style={{ marginTop: 4 }}>
                  <input type="checkbox" className="check" checked={!!steps[i]} onChange={(e) => setSteps((x) => ({ ...x, [i]: e.target.checked }))} /> {s}
                </label>
              ))}
            </div>
          )}
          {state.suggestion.reasoning && <p className="muted"><b>{t('assist.reasoning')}:</b> {state.suggestion.reasoning}</p>}
          <div className="modal-actions">
            <AiButtons labelKey="assist.askAgain" primary={false} onRun={ask} className="ai-buttons-left" />
            <button type="button" className="btn btn-primary" onClick={apply}>{t('assist.applySel')}</button>
          </div>
        </>
      )}
    </Modal>
  );
}
