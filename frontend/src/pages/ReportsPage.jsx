import { useState } from 'react';
import { Bar, BarChart, CartesianGrid, Cell, Legend, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import PageHeader from '../components/PageHeader.jsx';
import { api } from '../lib/api.js';
import { useLoad } from '../lib/hooks.js';
import { useI18n } from '../i18n/index.jsx';
import { addDays, fmtDate, fmtMin, weekStart } from '../lib/format.js';

const ABC_COLORS = { A: '#DC2626', B: '#EA580C', C: '#2563EB', D: '#7C3AED', E: '#64748B', none: '#CBD5E1' };
const Q_COLORS = { Q1: '#DC2626', Q2: '#16A34A', Q3: '#2563EB', Q4: '#64748B', none: '#CBD5E1' };
const tip = { contentStyle: { background: 'var(--surface)', border: '1px solid var(--border)', borderRadius: 8 } };

function Breakdown({ title, data, colors, label }) {
  const rows = Object.entries(data).filter(([, v]) => v > 0).map(([k, v]) => ({ k, name: label(k), v }));
  return (
    <section className="card">
      <h3 style={{ marginBottom: 8 }}>{title}</h3>
      {rows.length === 0 ? <div className="empty">—</div> : (
        <div style={{ height: Math.max(120, rows.length * 36) }}>
          <ResponsiveContainer>
            <BarChart data={rows} layout="vertical" margin={{ left: 4, right: 40 }}>
              <XAxis type="number" hide />
              <YAxis type="category" dataKey="name" width={170} tick={{ fontSize: 12, fill: 'var(--text)' }} />
              <Tooltip {...tip} formatter={(v) => [fmtMin(v), '']} />
              <Bar dataKey="v" radius={[0, 4, 4, 0]} label={{ position: 'right', fontSize: 11, fill: 'var(--text-muted)', formatter: fmtMin }}>
                {rows.map((r) => <Cell key={r.k} fill={colors[r.k]} />)}
              </Bar>
            </BarChart>
          </ResponsiveContainer>
        </div>
      )}
    </section>
  );
}

export default function ReportsPage() {
  const { t, lang } = useI18n();
  const [start, setStart] = useState(() => weekStart());
  const { data: r } = useLoad(() => api.get(`/stats/week?start=${start}`), [start]);
  const days = t('reports.days');
  return (
    <>
      <PageHeader pageKey="reports">
        <button type="button" className="btn" onClick={() => setStart(addDays(start, -7))}>‹</button>
        <span className="chip" style={{ alignSelf: 'center' }}>{t('reports.week', { start: fmtDate(start, lang), end: fmtDate(addDays(start, 6), lang) })}</span>
        <button type="button" className="btn" onClick={() => setStart(addDays(start, 7))}>›</button>
        <button type="button" className="btn" onClick={() => setStart(weekStart())}>{t('common.today')}</button>
      </PageHeader>
      {!r ? <p className="muted">{t('common.loading')}</p> : (
        <>
          <div className="grid grid-3" style={{ marginBottom: 16 }}>
            <div className="card kpi"><div className="kpi-label">{t('reports.minutes')}</div><div className="kpi-value">{fmtMin(r.totalMinutes)}</div></div>
            <div className="card kpi"><div className="kpi-label">{t('reports.frogs')}</div><div className="kpi-value">🐸 {r.frogsEaten}/{r.frogsSet}</div></div>
            <div className="card kpi"><div className="kpi-label">{t('reports.tomatoes')}</div><div className="kpi-value">🍅 {r.pomodoros} <span className="faint" style={{ fontSize: 16 }}>/ ⚡{r.interruptions}</span></div></div>
            <div className="card kpi"><div className="kpi-label">{t('reports.topPct')}</div><div className="kpi-value" style={{ color: '#F59E0B' }}>{r.topPct}%</div></div>
            <div className="card kpi"><div className="kpi-label">{t('reports.done')}</div><div className="kpi-value">✓ {r.doneCount}</div></div>
            <div className="card kpi"><div className="kpi-label">{t('reports.accuracy')}</div><div className="kpi-value">{r.estimateAccuracy == null ? '—' : `${r.estimateAccuracy}%`}</div>
              {r.estimateSamples > 0 && <div className="faint">n = {r.estimateSamples}</div>}</div>
          </div>
          <section className="card" style={{ marginBottom: 16 }}>
            <h2 style={{ marginBottom: 8 }}>{t('reports.daily')}</h2>
            <div style={{ height: 280 }}>
              <ResponsiveContainer>
                <BarChart data={r.daily.map((d, i) => ({ ...d, day: `${days[i]} ${fmtDate(d.date, lang)}` }))}>
                  <CartesianGrid strokeDasharray="3 3" stroke="var(--border)" vertical={false} />
                  <XAxis dataKey="day" tick={{ fontSize: 12, fill: 'var(--text-muted)' }} />
                  <YAxis tick={{ fontSize: 11, fill: 'var(--text-muted)' }} tickFormatter={(v) => `${Math.round(v / 60 * 10) / 10}h`} />
                  <Tooltip {...tip} formatter={(v, n) => [fmtMin(v), n]} />
                  <Legend />
                  <Bar dataKey="top20" stackId="a" name={t('reports.top20')} fill="#F59E0B" />
                  <Bar dataKey="other" stackId="a" name={t('reports.other')} fill="#94A3B8" radius={[4, 4, 0, 0]} />
                </BarChart>
              </ResponsiveContainer>
            </div>
          </section>
          <div className="grid grid-2">
            <Breakdown title={t('reports.byAbcde')} data={r.byAbcde} colors={ABC_COLORS} label={(k) => t(`abcde.${k}`)} />
            <Breakdown title={t('reports.byQuadrant')} data={r.byQuadrant} colors={Q_COLORS} label={(k) => (k === 'none' ? t('common.none') : `${k} · ${t(`quadrant.${k}s`)}`)} />
          </div>
        </>
      )}
    </>
  );
}
