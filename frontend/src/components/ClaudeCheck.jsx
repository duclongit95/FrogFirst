import { useState } from 'react';
import { api } from '../lib/api.js';
import { useI18n } from '../i18n/index.jsx';

/** 🩺 Runs "Reply with exactly the word OK" through the planner's Claude path. */
export default function ClaudeCheck({ small = false }) {
  const { t } = useI18n();
  const [state, setState] = useState(null);
  const run = async () => {
    setState({ busy: true });
    try { setState(await api.post('/ai-plan/test')); } catch (err) { setState({ ok: false, error: err.message, ms: 0 }); }
  };
  return (
    <div className="claude-check">
      <button type="button" className={`btn ${small ? 'btn-sm' : ''}`} disabled={state?.busy} onClick={run}>
        {state?.busy ? <><span className="spinner" /> {t('claude.checking')}</> : t('plan.check')}
      </button>
      {state && !state.busy && (
        state.ok
          ? <div className="check-ok">{t('claude.ok', { ms: state.ms, out: state.output })}</div>
          : <pre className="run-error">{t('claude.fail', { ms: state.ms })}{'\n'}{state.error}</pre>
      )}
    </div>
  );
}
