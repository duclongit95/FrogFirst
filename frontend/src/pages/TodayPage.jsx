import { useEffect, useState } from 'react';
import PageHeader from '../components/PageHeader.jsx';
import Quote from '../components/Quote.jsx';
import { api } from '../lib/api.js';
import { useI18n } from '../i18n/index.jsx';

export default function TodayPage() {
  const { t } = useI18n();
  const [health, setHealth] = useState(null);
  useEffect(() => { api.get('/health').then(setHealth).catch(() => setHealth({ ok: false })); }, []);
  return (
    <>
      <PageHeader pageKey="today" />
      <div className="grid grid-2" style={{ marginBottom: 16 }}>
        <div className="card kpi">
          <div className="kpi-label">{t('common.backend')}</div>
          <div className="kpi-value" style={{ fontSize: 18 }}>
            <span className={`status-dot ${health?.ok ? 'ok' : health ? 'err' : ''}`} />{' '}
            {health ? (health.ok ? t('common.online') : t('common.offline')) : t('common.loading')}
          </div>
        </div>
        <div className="card kpi">
          <div className="kpi-label">{t('common.database')}</div>
          <div className="kpi-value" style={{ fontSize: 18 }}>
            <span className={`status-dot ${health?.db ? 'ok' : health ? 'err' : ''}`} />{' '}
            {health ? (health.db ? t('common.online') : t('common.offline')) : t('common.loading')}
          </div>
        </div>
      </div>
      <div className="card placeholder-card empty" style={{ marginBottom: 16 }}>🚧 {t('common.comingSoon', { phase: 2 })}</div>
      <Quote />
    </>
  );
}
