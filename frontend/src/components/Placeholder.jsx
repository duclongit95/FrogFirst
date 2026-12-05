import PageHeader from './PageHeader.jsx';
import { useI18n } from '../i18n/index.jsx';

export default function Placeholder({ pageKey, phase }) {
  const { t } = useI18n();
  return (
    <>
      <PageHeader pageKey={pageKey} />
      <div className="card placeholder-card empty">🚧 {t('common.comingSoon', { phase })}</div>
    </>
  );
}
