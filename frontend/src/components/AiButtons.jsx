import { useEffect, useState } from 'react';
import { api } from '../lib/api.js';
import { useI18n } from '../i18n/index.jsx';

export const THINK_AGENTS = ['claude', 'agy'];
const ICON = { claude: '✨', agy: '🌀' };

// availability of claude / agy, fetched once and shared
let cache = null;
let pending = null;
function loadAgents() {
  if (cache) return Promise.resolve(cache);
  pending ||= api.get('/ai/agents').then((d) => {
    cache = Object.fromEntries(d.agents.map((a) => [a.id, a]));
    setTimeout(() => { cache = null; pending = null; }, 60000);
    return cache;
  }).catch(() => { pending = null; return {}; });
  return pending;
}

export function useThinkAgents() {
  const [agents, setAgents] = useState(cache);
  useEffect(() => { let alive = true; loadAgents().then((a) => alive && setAgents(a)); return () => { alive = false; }; }, []);
  return agents;
}

export const aiName = (t, agent) => t(`think.${agent || 'claude'}`);

/**
 * Two buttons – "… Claude" and "… Antigravity". `labelKey` is an i18n key with an {ai} placeholder.
 * A button is disabled (with the reason as tooltip) when its AI is not available on the Mac.
 */
export default function AiButtons({ labelKey, onRun, disabled = false, size = '', primary = true, className = '' }) {
  const { t } = useI18n();
  const agents = useThinkAgents();
  return (
    <div className={`ai-buttons ${className}`}>
      {THINK_AGENTS.map((id) => {
        const a = agents?.[id];
        const unavailable = agents && (!a || !a.available);
        return (
          <button key={id} type="button" disabled={disabled || unavailable}
            className={`btn ${size} ${primary ? (id === 'claude' ? 'btn-ai-solid' : 'btn-agy-solid') : (id === 'claude' ? 'btn-ai' : 'btn-agy')}`}
            title={unavailable ? `${aiName(t, id)}: ${t('think.unavailable')}` : ''}
            onClick={() => onRun(id)}>
            {ICON[id]} {t(labelKey, { ai: aiName(t, id) })}
          </button>
        );
      })}
    </div>
  );
}

export function AiChip({ agent }) {
  const { t } = useI18n();
  return <span className={`chip ai-chip ai-${agent || 'claude'}`}>{ICON[agent || 'claude']} {aiName(t, agent)}</span>;
}
