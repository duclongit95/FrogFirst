import { useState } from 'react';
import { api } from '../lib/api.js';
import { useI18n } from '../i18n/index.jsx';
import AiButtons, { aiName } from './AiButtons.jsx';

/** 🩺 Runs "Reply with exactly the word OK" through the planner's path, with Claude or Antigravity. */
export default function ClaudeCheck({ small = false }) {
  const { t } = useI18n();
  const [state, setState] = useState(null);
  const run = async (agent) => {
    setState({ busy: true, agent });
    try { setState(await api.post('/ai-plan/test', { agent })); } catch (err) { setState({ ok: false, agent, error: err.message, ms: 0 }); }
  };
  return (
    <div className="claude-check">
      {state?.busy
        ? <button type="button" className={`btn ${small ? 'btn-sm' : ''}`} disabled><span className="spinner" /> {t('claude.checking', { ai: aiName(t, state.agent) })}</button>
        : <AiButtons labelKey="think.check" onRun={run} size={small ? 'btn-sm' : ''} primary={false} />}
      {state && !state.busy && (
        state.ok
          ? <div className="check-ok">{t('claude.ok', { ai: aiName(t, state.agent), ms: state.ms, out: state.output })}</div>
          : <pre className="run-error">{t('claude.fail', { ai: aiName(t, state.agent), ms: state.ms })}{'\n'}{state.error}</pre>
      )}
    </div>
  );
}
