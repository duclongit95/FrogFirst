import { createContext, useContext, useEffect, useState } from 'react';

const ThemeContext = createContext(null);
const KEY = 'frogfirst.theme'; // 'light' | 'dark' | 'system'

function systemTheme() {
  return window.matchMedia?.('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
}

export function ThemeProvider({ children }) {
  const [mode, setMode] = useState(() => localStorage.getItem(KEY) || 'system');
  const [resolved, setResolved] = useState(() => (mode === 'system' ? systemTheme() : mode));

  useEffect(() => {
    localStorage.setItem(KEY, mode);
    const apply = () => {
      const t = mode === 'system' ? systemTheme() : mode;
      setResolved(t);
      document.documentElement.dataset.theme = t;
    };
    apply();
    const mq = window.matchMedia?.('(prefers-color-scheme: dark)');
    mq?.addEventListener('change', apply);
    return () => mq?.removeEventListener('change', apply);
  }, [mode]);

  const toggle = () => setMode(resolved === 'dark' ? 'light' : 'dark');
  return <ThemeContext.Provider value={{ mode, setMode, resolved, toggle }}>{children}</ThemeContext.Provider>;
}

export const useTheme = () => useContext(ThemeContext);
