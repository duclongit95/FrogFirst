import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { NAV } from './nav.js';
import { api } from './api.js';
import { useUI } from './ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { ymd } from './format.js';

const OVERLAY = '.modal-backdrop, .drawer-backdrop, .frog-mode';

function isTyping(el) {
  if (!el) return false;
  const tag = el.tagName;
  return el.isContentEditable || tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT';
}

/** Global single-key shortcuts. Disabled while typing or while a dialog/drawer/Frog Mode is open. */
export function useShortcuts() {
  const navigate = useNavigate();
  const { newTask, openFrogMode, toast } = useUI();
  const { t } = useI18n();
  const [help, setHelp] = useState(false);

  useEffect(() => {
    const onKey = async (e) => {
      if (e.metaKey || e.ctrlKey || e.altKey || e.repeat) return;
      if (isTyping(e.target) || document.querySelector(OVERLAY)) return;
      const key = e.key;
      if (key === '?') { e.preventDefault(); setHelp(true); return; }
      if (key === 'n') { e.preventDefault(); newTask(); return; }
      if (key === 'f') {
        e.preventDefault();
        try {
          const r = await api.get(`/tasks/frog?date=${ymd()}`);
          if (r.frog) openFrogMode(r.frog._id); else toast(t('today.noFrog'), 'info');
        } catch (err) { toast(err.message, 'error'); }
        return;
      }
      const item = NAV.find((x) => x.shortcut === key);
      if (item) { e.preventDefault(); navigate(item.path); }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [navigate, newTask, openFrogMode, toast, t]);

  return { help, closeHelp: () => setHelp(false) };
}
