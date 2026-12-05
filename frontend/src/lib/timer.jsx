// Manual timer (single handle). Server is the source of truth; the client just ticks locally.
import { createContext, useCallback, useContext, useEffect, useState } from 'react';
import { api } from './api.js';
import { useInterval } from './hooks.js';
import { useUI } from './ui.jsx';

const TimerContext = createContext(null);

export function TimerProvider({ children }) {
  const { refresh, toast, version } = useUI();
  const [active, setActive] = useState(null);

  const sync = useCallback(async () => {
    try { setActive((await api.get('/timer')).active); } catch { /* offline: keep last state */ }
  }, []);
  // re-sync whenever data changes elsewhere (e.g. a pomodoro start stops the manual timer server-side)
  useEffect(() => { sync(); }, [sync, version]);
  useInterval(sync, 15000);

  const start = useCallback(async (taskId, kind = 'free') => {
    try {
      const r = await api.post('/timer/start', { task: taskId || null, kind });
      setActive(r.active);
      refresh();
    } catch (err) { toast(err.message, 'error'); }
  }, [refresh, toast]);

  const stop = useCallback(async () => {
    try {
      await api.post('/timer/stop');
      setActive(null);
      refresh();
    } catch (err) { toast(err.message, 'error'); }
  }, [refresh, toast]);

  const activeTaskId = active?.task?._id ?? null;
  return <TimerContext.Provider value={{ active, activeTaskId, start, stop, sync }}>{children}</TimerContext.Provider>;
}

export const useTimer = () => useContext(TimerContext);
