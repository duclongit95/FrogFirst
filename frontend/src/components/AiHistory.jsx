import { api } from '../lib/api.js';
import { useLoad, useInterval } from '../lib/hooks.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { RunStatus } from './RunViewer.jsx';

export default function AiHistory({ taskId }) {
  const { t, lang } = useI18n();
  const { openRun } = useUI();
  const { data, reload } = useLoad(() => api.get(`/runs?task=${taskId}&limit=20`), [taskId]);
  useInterval(reload, data?.some((r) => ['queued', 'running', 'handoff'].includes(r.status)) ? 4000 : null);
  if (!data?.length) return <p className="faint">{t('ai.noRuns')}</p>;
  return (
    <div className="ai-history">
      {data.map((r) => (
        <button key={r._id} type="button" className="ai-hist-row" onClick={() => openRun(r._id)}>
          <span>{r.agentName}</span>
          <RunStatus status={r.status} />
          <span className="faint">{new Date(r.createdAt).toLocaleString(lang === 'vi' ? 'vi-VN' : 'en-GB', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' })}</span>
        </button>
      ))}
    </div>
  );
}
