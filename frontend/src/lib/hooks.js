import { useCallback, useEffect, useRef, useState } from 'react';
import { useUI } from './ui.jsx';

/** Load data from an async fn; reloads when deps change or the global data version bumps. */
export function useLoad(fn, deps = []) {
  const { version } = useUI();
  const [state, setState] = useState({ data: null, error: null, loading: true });
  const fnRef = useRef(fn);
  fnRef.current = fn;
  const reload = useCallback(async () => {
    try {
      const data = await fnRef.current();
      setState({ data, error: null, loading: false });
    } catch (error) {
      setState((s) => ({ ...s, error, loading: false }));
    }
  }, []);
  useEffect(() => { reload(); }, [version, ...deps]); // eslint-disable-line react-hooks/exhaustive-deps
  return { ...state, reload, setData: (data) => setState((s) => ({ ...s, data })) };
}

export function useInterval(fn, ms) {
  const ref = useRef(fn);
  ref.current = fn;
  useEffect(() => {
    if (ms == null) return undefined;
    const id = setInterval(() => ref.current(), ms);
    return () => clearInterval(id);
  }, [ms]);
}

/** Re-render every `ms` (for ticking clocks). */
export function useNow(ms = 1000) {
  const [now, setNow] = useState(() => Date.now());
  useInterval(() => setNow(Date.now()), ms);
  return now;
}
