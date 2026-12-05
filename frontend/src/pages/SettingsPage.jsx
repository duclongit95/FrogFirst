import { useEffect, useRef, useState } from 'react';
import PageHeader from '../components/PageHeader.jsx';
import { api } from '../lib/api.js';
import { useLoad } from '../lib/hooks.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';
import { useSettings } from '../lib/settings.jsx';
import { useTheme } from '../lib/theme.jsx';
import { ymd } from '../lib/format.js';
import { bell, notify } from '../lib/sound.js';
import ClaudeCheck from '../components/ClaudeCheck.jsx';

function Num({ label, value, onChange, min, max, step = 1 }) {
  return <label className="field"><span>{label}</span><input className="input" type="number" min={min} max={max} step={step} value={value} onChange={(e) => onChange(e.target.value === '' ? '' : Number(e.target.value))} /></label>;
}

function GeneralSettings() {
  const { t, lang, setLang } = useI18n();
  const { settings, update } = useSettings();
  const { mode, setMode } = useTheme();
  const { toast } = useUI();
  const [f, setF] = useState(null);
  useEffect(() => { if (settings && !f) setF({ ...settings, keyAreasText: (settings.keyAreas || []).join('\n') }); }, [settings, f]);
  if (!f) return null;
  const set = (k) => (v) => setF((x) => ({ ...x, [k]: v?.target ? v.target.value : v }));
  const save = async () => {
    try {
      // only the fields of this group – other groups save their own fields
      await update({
        urgentDays: f.urgentDays, focusMinutes: f.focusMinutes, defaultWorkdir: f.defaultWorkdir, ollamaModel: f.ollamaModel,
        keyAreas: f.keyAreasText.split('\n').map((s) => s.trim()).filter(Boolean),
      });
      toast(t('common.saved'), 'success');
    } catch (e) { toast(e.message, 'error'); }
  };
  return (
    <section className="card settings-card">
      <h2>{t('settings.general')}</h2>
      <div className="grid grid-2">
        <label className="field"><span>{t('common.language')}</span>
          <select className="select" value={lang} onChange={(e) => { setLang(e.target.value); set('language')(e.target.value); }}>
            <option value="vi">Tiếng Việt</option><option value="en">English</option>
          </select></label>
        <label className="field"><span>{t('common.theme')}</span>
          <select className="select" value={mode} onChange={(e) => setMode(e.target.value)}>
            <option value="system">Auto</option><option value="light">{t('common.light')}</option><option value="dark">{t('common.dark')}</option>
          </select></label>
        <Num label={t('settings.urgentDays')} value={f.urgentDays} onChange={set('urgentDays')} min={0} max={30} />
        <Num label={t('settings.focusMinutes')} value={f.focusMinutes} onChange={set('focusMinutes')} min={5} max={240} step={5} />
        <label className="field"><span>{t('settings.defaultWorkdir')}</span><input className="input mono" value={f.defaultWorkdir} onChange={set('defaultWorkdir')} /></label>
        <label className="field"><span>{t('settings.ollamaModel')}</span><input className="input mono" value={f.ollamaModel} onChange={set('ollamaModel')} placeholder="llama3.2" /></label>
      </div>
      <label className="field" style={{ marginTop: 12 }}><span>{t('settings.keyAreas')} <span className="faint">· {t('settings.keyAreasHint')}</span></span>
        <textarea className="textarea" rows={5} value={f.keyAreasText} onChange={set('keyAreasText')} /></label>
      <div style={{ marginTop: 12 }}><button type="button" className="btn btn-primary" onClick={save}>{t('common.save')}</button></div>
    </section>
  );
}

function DataSettings() {
  const { t } = useI18n();
  const { refresh, toast, confirm } = useUI();
  const { reload: reloadSettings } = useSettings();
  const { data: sample, reload } = useLoad(() => api.get('/data/sample'));
  const fileRef = useRef(null);
  const [busy, setBusy] = useState(false);

  const exportJson = async () => {
    const data = await api.get('/data/backup');
    const url = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' }));
    const a = Object.assign(document.createElement('a'), { href: url, download: `frogfirst-backup-${ymd()}.json` });
    a.click();
    URL.revokeObjectURL(url);
  };
  const importJson = async (file) => {
    if (!file) return;
    try {
      const json = JSON.parse(await file.text());
      if (!(await confirm(t('settings.importConfirm'), { danger: true, okLabel: t('settings.import').replace('…', '') }))) return;
      setBusy(true);
      const r = await api.post('/data/backup/restore', json);
      toast(t('settings.importDone', r), 'success');
      refresh(); reloadSettings(); reload();
    } catch (e) { toast(`${t('common.error')}: ${e.message}`, 'error'); } finally { setBusy(false); fileRef.current.value = ''; }
  };
  const createSample = async () => {
    setBusy(true);
    try { await api.post('/data/sample'); toast(t('settings.sampleCreated'), 'success'); refresh(); reload(); } catch (e) { toast(e.message, 'error'); } finally { setBusy(false); }
  };
  const deleteSample = async () => {
    if (!(await confirm(t('settings.sampleDeleteConfirm', sample), { danger: true, okLabel: t('common.delete') }))) return;
    setBusy(true);
    try { const r = await api.del('/data/sample'); toast(t('settings.sampleDeleted', r), 'success'); refresh(); reload(); } catch (e) { toast(e.message, 'error'); } finally { setBusy(false); }
  };
  const hasSample = sample && (sample.tasks > 0 || sample.goals > 0);
  return (
    <section className="card settings-card">
      <h2>{t('settings.data')}</h2>
      <div className="btn-row">
        <button type="button" className="btn" onClick={exportJson}>{t('settings.export')}</button>
        <button type="button" className="btn" disabled={busy} onClick={() => fileRef.current.click()}>{t('settings.import')}</button>
        <input ref={fileRef} type="file" accept="application/json,.json" hidden onChange={(e) => importJson(e.target.files[0])} />
      </div>
      <div className="btn-row">
        <button type="button" className="btn" disabled={busy} onClick={createSample}>🧪 {t('settings.sampleCreate')}</button>
        {hasSample && <button type="button" className="btn btn-danger" disabled={busy} onClick={deleteSample}>🗑 {t('settings.sampleDelete', sample)}</button>}
      </div>
    </section>
  );
}

function PomodoroSettings() {
  const { t } = useI18n();
  const { settings, update } = useSettings();
  const { toast, refresh } = useUI();
  const [f, setF] = useState(null);
  useEffect(() => { if (settings && !f) setF(settings); }, [settings, f]);
  if (!f) return null;
  const set = (k) => (v) => setF((x) => ({ ...x, [k]: v }));
  const save = async () => {
    try {
      await update({ pomodoroWork: f.pomodoroWork, pomodoroShortBreak: f.pomodoroShortBreak, pomodoroLongBreak: f.pomodoroLongBreak,
        pomodoroLongEvery: f.pomodoroLongEvery, pomodoroAutoBreak: f.pomodoroAutoBreak, pomodoroSound: f.pomodoroSound });
      toast(t('common.saved'), 'success'); refresh();
    } catch (e) { toast(e.message, 'error'); }
  };
  const testNotif = async () => {
    if (!('Notification' in window)) return;
    const perm = Notification.permission === 'default' ? await Notification.requestPermission() : Notification.permission;
    if (perm === 'granted') { bell('work'); notify('🍅 FrogFirst', t('pomo.evWorkDone')); } else toast(t('settings.notifDenied'), 'error');
  };
  return (
    <section className="card settings-card">
      <h2>🍅 {t('settings.pomodoro')}</h2>
      <div className="grid grid-2">
        <Num label={t('settings.pomoWork')} value={f.pomodoroWork} onChange={set('pomodoroWork')} min={1} max={120} />
        <Num label={t('settings.pomoShort')} value={f.pomodoroShortBreak} onChange={set('pomodoroShortBreak')} min={1} max={60} />
        <Num label={t('settings.pomoLong')} value={f.pomodoroLongBreak} onChange={set('pomodoroLongBreak')} min={1} max={90} />
        <Num label={t('settings.pomoEvery')} value={f.pomodoroLongEvery} onChange={set('pomodoroLongEvery')} min={2} max={12} />
      </div>
      <label className="check-line"><input type="checkbox" className="check" checked={!!f.pomodoroAutoBreak} onChange={(e) => set('pomodoroAutoBreak')(e.target.checked)} /> {t('settings.pomoAuto')}</label>
      <label className="check-line"><input type="checkbox" className="check" checked={!!f.pomodoroSound} onChange={(e) => set('pomodoroSound')(e.target.checked)} /> {t('settings.pomoSound')}</label>
      <div className="btn-row">
        <button type="button" className="btn btn-primary" onClick={save}>{t('common.save')}</button>
        <button type="button" className="btn" onClick={testNotif}>{t('settings.notifTest')}</button>
      </div>
    </section>
  );
}

function ClaudeSettings() {
  const { t } = useI18n();
  const { settings, update } = useSettings();
  const { toast } = useUI();
  const [f, setF] = useState(null);
  useEffect(() => { if (settings && !f) setF(settings); }, [settings, f]);
  if (!f) return null;
  const set = (k) => (v) => setF((x) => ({ ...x, [k]: v?.target ? v.target.value : v }));
  const save = async () => {
    try {
      await update({ aiPlanAuto: !!f.aiPlanAuto, aiPlanTime: f.aiPlanTime, aiPlanModel: f.aiPlanModel.trim(), aiPlanCapacityMin: f.aiPlanCapacityMin, workdayStart: f.workdayStart });
      toast(t('common.saved'), 'success');
    } catch (e) { toast(e.message, 'error'); }
  };
  return (
    <section className="card card-ai settings-card">
      <h2>✨ {t('settings.claude')}</h2>
      <label className="check-line" style={{ marginTop: 0 }}><input type="checkbox" className="check" checked={!!f.aiPlanAuto} onChange={(e) => set('aiPlanAuto')(e.target.checked)} /> {t('claude.auto')}</label>
      <div className="grid grid-2" style={{ marginTop: 10 }}>
        <label className="field"><span>{t('claude.autoTime')}</span><input className="input" type="time" value={f.aiPlanTime} onChange={set('aiPlanTime')} /></label>
        <label className="field"><span>{t('claude.model')}</span><input className="input mono" value={f.aiPlanModel} onChange={set('aiPlanModel')} placeholder={t('claude.modelPh')} /></label>
        <label className="field"><span>{t('settings.workdayStart')}</span><input className="input" type="time" value={f.workdayStart} onChange={set('workdayStart')} /></label>
        <Num label={t('settings.capacity')} value={f.aiPlanCapacityMin} onChange={set('aiPlanCapacityMin')} min={30} max={960} step={15} />
      </div>
      <div className="btn-row"><button type="button" className="btn btn-primary" onClick={save}>{t('common.save')}</button></div>
      <div style={{ marginTop: 12 }}><ClaudeCheck /></div>
    </section>
  );
}

function EveningSettings() {
  const { t } = useI18n();
  const { settings, update } = useSettings();
  const { toast } = useUI();
  const [f, setF] = useState(null);
  useEffect(() => { if (settings && !f) setF(settings); }, [settings, f]);
  if (!f) return null;
  const save = async () => {
    try { await update({ eveningReminder: !!f.eveningReminder, eveningReminderTime: f.eveningReminderTime }); toast(t('common.saved'), 'success'); } catch (e) { toast(e.message, 'error'); }
  };
  return (
    <section className="card settings-card">
      <h2>🌙 {t('settings.evening')}</h2>
      <label className="check-line" style={{ marginTop: 0 }}><input type="checkbox" className="check" checked={!!f.eveningReminder} onChange={(e) => setF((x) => ({ ...x, eveningReminder: e.target.checked }))} /> {t('evening.enabled')}</label>
      <div className="grid grid-2" style={{ marginTop: 10 }}>
        <label className="field"><span>{t('evening.time')}</span><input className="input" type="time" value={f.eveningReminderTime} onChange={(e) => setF((x) => ({ ...x, eveningReminderTime: e.target.value }))} /></label>
      </div>
      <div className="btn-row"><button type="button" className="btn btn-primary" onClick={save}>{t('common.save')}</button></div>
    </section>
  );
}

export default function SettingsPage() {
  const { t } = useI18n();
  return (
    <>
      <PageHeader pageKey="settings" />
      <div className="grid" style={{ maxWidth: 860 }}>
        <GeneralSettings />
        <ClaudeSettings />
        <PomodoroSettings />
        <EveningSettings />
        <DataSettings />
      </div>
    </>
  );
}
