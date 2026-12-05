// Client side of the server-driven pomodoro: ticks locally, re-syncs with the server,
// rings the bell / notifies on phase changes and keeps the tab title up to date.
import { createContext, useCallback, useContext, useEffect, useRef, useState } from 'react';
import { api } from './api.js';
import { useInterval, useNow } from './hooks.js';
import { useUI } from './ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { bell, notify, unlockAudio, askNotificationPermission } from './sound.js';
import { fmtClock } from './format.js';

const PomodoroContext = createContext(null);
const BASE_TITLE = 'FrogFirst';

export function PomodoroProvider({ children }) {
  const { version, refresh, toast } = useUI();
  const { t } = useI18n();
  const [data, setData] = useState(null);
  const skew = useRef(0);
  const lastEventAt = useRef(undefined);
  const syncing = useRef(false);
  const now = useNow(1000);

  const apply = useCallback((d) => {
    skew.current = new Date(d.now).getTime() - Date.now();
    const evAt = d.state.lastEventAt ? new Date(d.state.lastEventAt).getTime() : null;
    if (lastEventAt.current !== undefined && evAt && evAt !== lastEventAt.current) {
      const ev = d.state.lastEvent;
      const msg = {
        work_completed: t('pomo.evWorkDone'), break_started: t('pomo.evBreak'), break_completed: t('pomo.evBreakDone'),
      }[ev];
      if (msg) {
        if (d.sound) bell(ev === 'break_completed' ? 'break' : 'work');
        notify('🍅 FrogFirst', msg);
        toast(msg, 'success');
        if (ev === 'work_completed') refresh();
      }
    }
    lastEventAt.current = evAt;
    setData(d);
  }, [t, toast, refresh]);

  const sync = useCallback(async () => {
    if (syncing.current) return;
    syncing.current = true;
    try { apply(await api.get('/pomodoro')); } catch { /* offline */ } finally { syncing.current = false; }
  }, [apply]);

  useEffect(() => { sync(); }, [sync, version]);
  useInterval(sync, 15000);

  const state = data?.state;
  const serverNow = now + skew.current;
  const remaining = state?.running && state.endsAt
    ? Math.max(0, (new Date(state.endsAt).getTime() - serverNow) / 1000)
    : state?.remainingSec ?? 0;

  // reached a boundary locally → ask the server to advance (retry every 2 s until it has)
  const atBoundary = !!state?.running && remaining <= 0;
  useEffect(() => { if (atBoundary) sync(); }, [atBoundary]); // eslint-disable-line react-hooks/exhaustive-deps
  useInterval(sync, atBoundary ? 2000 : null);

  // tab title: 🍅 12:34 / ☕ 04:59
  useEffect(() => {
    if (!state || state.phase === 'idle') { document.title = BASE_TITLE; return; }
    const icon = state.phase === 'work' ? '🍅' : '☕';
    document.title = `${icon} ${fmtClock(remaining)}${state.running ? '' : ' ⏸'} · ${BASE_TITLE}`;
  }, [state, Math.ceil(remaining)]); // eslint-disable-line react-hooks/exhaustive-deps

  const act = useCallback(async (action, body = {}) => {
    unlockAudio();
    if (action === 'start') askNotificationPermission();
    try {
      apply(await api.post(`/pomodoro/${action}`, body));
      if (['start', 'stop', 'skip'].includes(action)) refresh();
    } catch (err) { toast(err.message, 'error'); }
  }, [apply, refresh, toast]);

  const total = state ? (state.phase === 'work' ? data.config.work : state.phase === 'long_break' ? data.config.long : data.config.short) * 60 : 0;
  const value = {
    data, state, config: data?.config, today: data?.today, remaining, total,
    active: !!state && state.phase !== 'idle',
    start: (task) => act('start', { task }), pause: () => act('pause'), resume: () => act('resume'),
    skip: () => act('skip'), stop: () => act('stop'), interrupt: () => act('interrupt'), sync,
  };
  return <PomodoroContext.Provider value={value}>{children}</PomodoroContext.Provider>;
}

export const usePomodoro = () => useContext(PomodoroContext);
