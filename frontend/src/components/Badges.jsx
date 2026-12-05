import { useI18n } from '../i18n/index.jsx';

export function AbcdeBadge({ value, rank }) {
  const { t } = useI18n();
  return (
    <span className={`badge badge-${value || 'none'}`} title={t(`abcde.${value || 'none'}`)}>
      {value || '·'}{value && rank ? rank : ''}
    </span>
  );
}

export function QuadrantBadge({ value }) {
  const { t } = useI18n();
  if (!value) return null;
  return <span className={`badge badge-${value}`} title={t(`quadrant.${value}`)}>{value}</span>;
}
