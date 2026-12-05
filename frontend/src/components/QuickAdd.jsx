import { useState } from 'react';
import { api } from '../lib/api.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';

export default function QuickAdd({ defaults = {}, placeholder }) {
  const [title, setTitle] = useState('');
  const { refresh, toast } = useUI();
  const { t } = useI18n();
  const submit = async (e) => {
    e.preventDefault();
    if (!title.trim()) return;
    try {
      await api.post('/tasks', { ...defaults, title: title.trim() });
      setTitle('');
      refresh();
    } catch (err) { toast(err.message, 'error'); }
  };
  return (
    <form onSubmit={submit} className="quick-add">
      <input className="input" value={title} onChange={(e) => setTitle(e.target.value)}
        placeholder={placeholder || t('task.quickAdd', { letter: defaults.abcde || '' })} />
    </form>
  );
}
