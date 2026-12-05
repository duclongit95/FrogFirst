// App-wide UI state: task drawer, frog mode, confirm dialog, toasts and a data "version" to trigger reloads.
import { createContext, useCallback, useContext, useMemo, useRef, useState } from 'react';

const UIContext = createContext(null);

export function UIProvider({ children }) {
  const [drawer, setDrawer] = useState(null); // { id } | { defaults }
  const [frogTask, setFrogTask] = useState(null);
  const [delegateTask, setDelegateTask] = useState(null); // task object
  const [runId, setRunId] = useState(null);
  const [assistTask, setAssistTask] = useState(null);
  const [confirmState, setConfirmState] = useState(null);
  const [toasts, setToasts] = useState([]);
  const [version, setVersion] = useState(0);
  const toastId = useRef(0);

  const refresh = useCallback(() => setVersion((v) => v + 1), []);
  const openTask = useCallback((id) => setDrawer({ id }), []);
  const newTask = useCallback((defaults = {}) => setDrawer({ id: null, defaults }), []);
  const closeDrawer = useCallback(() => setDrawer(null), []);
  const openFrogMode = useCallback((taskId) => setFrogTask(taskId), []);
  const closeFrogMode = useCallback(() => setFrogTask(null), []);
  const openDelegate = useCallback((task) => setDelegateTask(task), []);
  const closeDelegate = useCallback(() => setDelegateTask(null), []);
  const openRun = useCallback((id) => setRunId(id), []);
  const closeRun = useCallback(() => setRunId(null), []);
  const openAssist = useCallback((task, agent = 'claude') => setAssistTask({ ...task, __agent: agent }), []);
  const closeAssist = useCallback(() => setAssistTask(null), []);

  const toast = useCallback((message, kind = 'info') => {
    const id = ++toastId.current;
    setToasts((ts) => [...ts, { id, message, kind }]);
    setTimeout(() => setToasts((ts) => ts.filter((x) => x.id !== id)), kind === 'error' ? 7000 : 3500);
  }, []);

  /** Promise-based confirm dialog. */
  const confirm = useCallback((message, { danger = false, okLabel } = {}) => new Promise((resolve) => {
    setConfirmState({ message, danger, okLabel, resolve });
  }), []);
  const settleConfirm = (ok) => { confirmState?.resolve(ok); setConfirmState(null); };

  const value = useMemo(() => ({
    drawer, openTask, newTask, closeDrawer, frogTask, openFrogMode, closeFrogMode,
    delegateTask, openDelegate, closeDelegate, runId, openRun, closeRun, assistTask, openAssist, closeAssist,
    toast, toasts, confirm, confirmState, settleConfirm, version, refresh,
  }), [drawer, frogTask, delegateTask, runId, assistTask, toasts, confirmState, version]); // eslint-disable-line react-hooks/exhaustive-deps

  return <UIContext.Provider value={value}>{children}</UIContext.Provider>;
}

export const useUI = () => useContext(UIContext);
