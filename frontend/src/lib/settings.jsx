import { createContext, useCallback, useContext, useEffect, useState } from 'react';
import { api } from './api.js';

const SettingsContext = createContext(null);

export function SettingsProvider({ children }) {
  const [settings, setSettings] = useState(null);
  const [error, setError] = useState(null);

  const reload = useCallback(async () => {
    try {
      setSettings(await api.get('/settings'));
      setError(null);
    } catch (err) {
      setError(err);
    }
  }, []);

  useEffect(() => { reload(); }, [reload]);

  const update = useCallback(async (patch) => {
    setSettings((s) => (s ? { ...s, ...patch } : s));
    const next = await api.patch('/settings', patch);
    setSettings(next);
    return next;
  }, []);

  return <SettingsContext.Provider value={{ settings, error, reload, update }}>{children}</SettingsContext.Provider>;
}

export const useSettings = () => useContext(SettingsContext);
