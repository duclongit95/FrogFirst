import { useMemo } from 'react';
import { useI18n } from '../i18n/index.jsx';

export default function Quote() {
  const { t } = useI18n();
  const quotes = t('quotes');
  const idx = useMemo(() => new Date().getDate() % (Array.isArray(quotes) ? quotes.length : 1), [quotes]);
  if (!Array.isArray(quotes)) return null;
  return <blockquote className="quote">“{quotes[idx]}” <span className="faint">{t('quoteAuthor')}</span></blockquote>;
}
