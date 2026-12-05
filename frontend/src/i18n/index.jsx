import { createContext, useCallback, useContext, useEffect, useMemo, useState } from 'react';
import vi from './vi.js';
import en from './en.js';
import { useSettings } from '../lib/settings.jsx';

const DICTS = { vi, en };
const KEY = 'frogfirst.lang';
const I18nContext = createContext(null);

function lookup(dict, key) {
  return key.split('.').reduce((o, k) => (o == null ? o : o[k]), dict);
}

export function I18nProvider({ children }) {
  const { settings, update } = useSettings();
  const [lang, setLangState] = useState(() => localStorage.getItem(KEY) || 'vi');

  // settings from the backend are the source of truth once loaded
  useEffect(() => {
    if (settings?.language && settings.language !== lang) setLangState(settings.language);
  }, [settings?.language]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    localStorage.setItem(KEY, lang);
    document.documentElement.lang = lang;
  }, [lang]);

  const setLang = useCallback((next) => {
    setLangState(next);
    update({ language: next }).catch(() => {});
  }, [update]);

  const t = useCallback((key, vars) => {
    let s = lookup(DICTS[lang], key) ?? lookup(DICTS.vi, key) ?? key;
    if (typeof s === 'string' && vars) s = s.replace(/\{(\w+)\}/g, (_, k) => (vars[k] ?? `{${k}}`));
    return s;
  }, [lang]);

  const value = useMemo(() => ({ lang, setLang, t }), [lang, setLang, t]);
  return <I18nContext.Provider value={value}>{children}</I18nContext.Provider>;
}

export const useI18n = () => useContext(I18nContext);
