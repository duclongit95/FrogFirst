import { useI18n } from '../i18n/index.jsx';

export default function PageHeader({ pageKey, children }) {
  const { t } = useI18n();
  return (
    <header className="page-header">
      <div>
        <h1>{t(`nav.${pageKey}`)}</h1>
        <p>{t(`pageDesc.${pageKey}`)}</p>
      </div>
      {children && <div style={{ display: 'flex', gap: 8 }}>{children}</div>}
    </header>
  );
}
