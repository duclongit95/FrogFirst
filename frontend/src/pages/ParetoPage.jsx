import { Bar, CartesianGrid, Cell, ComposedChart, Line, ReferenceLine, ResponsiveContainer, Tooltip, XAxis, YAxis, BarChart } from 'recharts';
import PageHeader from '../components/PageHeader.jsx';
import { api } from '../lib/api.js';
import { useLoad } from '../lib/hooks.js';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';

const ORANGE = '#F59E0B';
const MUTED = '#94A3B8';
const GREEN = '#3FA34D';

export default function ParetoPage() {
  const { t } = useI18n();
  const { openTask } = useUI();
  const { data } = useLoad(() => api.get('/stats/pareto'));
  if (!data) return <><PageHeader pageKey="pareto" /><p className="muted">{t('common.loading')}</p></>;
  const chart = data.curve.map((p, i) => ({ ...p, idx: i + 1, label: p.title.length > 22 ? `${p.title.slice(0, 21)}…` : p.title }));
  const byGoal = data.byGoal.map((g) => ({ ...g, name: g.title || t('common.noGoal'), fill: g.color || MUTED }));

  return (
    <>
      <PageHeader pageKey="pareto" />
      <div className="grid grid-3" style={{ marginBottom: 16 }}>
        <div className="card kpi"><div className="kpi-label">{t('pareto.topShare')}</div><div className="kpi-value" style={{ color: ORANGE }}>{Math.round(data.topShare)}%</div>
          <div className="faint">★ {data.topCount} / {data.openCount}</div></div>
        <div className="card kpi"><div className="kpi-label">{t('pareto.open')}</div><div className="kpi-value">{data.openCount}</div></div>
        <div className="card kpi"><div className="kpi-label">{t('pareto.weekTime')}</div><div className="kpi-value">{data.weekTopTimePct}%</div></div>
      </div>

      <section className="card" style={{ marginBottom: 16 }}>
        <h2>{t('pareto.chart')}</h2>
        <p className="faint" style={{ margin: '4px 0 12px' }}>{t('pareto.explain')}</p>
        {chart.length === 0 ? <div className="empty">{t('pareto.empty')}</div> : (
          <div style={{ width: '100%', height: 380 }}>
            <ResponsiveContainer>
              <ComposedChart data={chart} margin={{ top: 8, right: 8, bottom: 70, left: 0 }}>
                <CartesianGrid strokeDasharray="3 3" stroke="var(--border)" vertical={false} />
                <XAxis dataKey="label" interval={0} angle={-35} textAnchor="end" tick={{ fontSize: 11, fill: 'var(--text-muted)' }} height={80} />
                <YAxis yAxisId="v" tick={{ fontSize: 11, fill: 'var(--text-muted)' }} />
                <YAxis yAxisId="p" orientation="right" domain={[0, 100]} unit="%" tick={{ fontSize: 11, fill: 'var(--text-muted)' }} />
                <Tooltip contentStyle={{ background: 'var(--surface)', border: '1px solid var(--border)', borderRadius: 8 }}
                  labelFormatter={(_, p) => p?.[0]?.payload?.title}
                  formatter={(v, name) => (name === 'cumPct' ? [`${v}%`, t('pareto.cum')] : [v, t('pareto.value')])} />
                <ReferenceLine yAxisId="p" y={80} stroke="#DC2626" strokeDasharray="5 4" label={{ value: '80%', fill: '#DC2626', fontSize: 11, position: 'insideTopRight' }} />
                <Bar yAxisId="v" dataKey="value" radius={[4, 4, 0, 0]} onClick={(d) => openTask(d.id)} cursor="pointer">
                  {chart.map((p) => <Cell key={p.id} fill={p.top ? ORANGE : MUTED} />)}
                </Bar>
                <Line yAxisId="p" dataKey="cumPct" stroke={GREEN} strokeWidth={2.5} dot={{ r: 2.5 }} type="monotone" />
              </ComposedChart>
            </ResponsiveContainer>
          </div>
        )}
      </section>

      <section className="card">
        <h2 style={{ marginBottom: 12 }}>{t('pareto.byGoal')}</h2>
        {byGoal.length === 0 ? <div className="empty">{t('pareto.empty')}</div> : (
          <div style={{ width: '100%', height: Math.max(120, byGoal.length * 44) }}>
            <ResponsiveContainer>
              <BarChart data={byGoal} layout="vertical" margin={{ left: 8, right: 24 }}>
                <XAxis type="number" hide />
                <YAxis type="category" dataKey="name" width={240} tick={{ fontSize: 12, fill: 'var(--text)' }} />
                <Tooltip contentStyle={{ background: 'var(--surface)', border: '1px solid var(--border)', borderRadius: 8 }} formatter={(v) => [v, t('pareto.value')]} />
                <Bar dataKey="value" radius={[0, 4, 4, 0]} label={{ position: 'right', fontSize: 11, fill: 'var(--text-muted)' }}>
                  {byGoal.map((g) => <Cell key={g.name} fill={g.fill} />)}
                </Bar>
              </BarChart>
            </ResponsiveContainer>
          </div>
        )}
      </section>
    </>
  );
}
