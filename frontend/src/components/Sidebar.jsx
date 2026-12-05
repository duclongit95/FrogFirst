import { NavLink, Link } from 'react-router-dom';
import { NAV } from '../lib/nav.js';
import { useI18n } from '../i18n/index.jsx';
import { useTheme } from '../lib/theme.jsx';

export default function Sidebar({ onNewTask }) {
  const { t, lang, setLang } = useI18n();
  const { resolved, toggle } = useTheme();
  return (
    <aside className="sidebar">
      <Link to="/" className="sidebar-logo" aria-label="FrogFirst">
        <img src="/logo-icon.svg" alt="" />
        <div>
          <div className="word"><span className="g">Frog</span><span className="o">First</span></div>
          <span className="tag">{t('app.tagline')}</span>
        </div>
      </Link>
      <nav className="nav">
        {NAV.map((item) => (
          <NavLink key={item.key} to={item.path} end={item.path === '/'}>
            <span className="ico" aria-hidden>{item.icon}</span>
            <span className="label">{t(`nav.${item.key}`)}</span>
            <kbd>{item.shortcut}</kbd>
          </NavLink>
        ))}
      </nav>
      <div className="sidebar-footer">
        <div className="row">
          <button type="button" className={`btn-ghost-dark ${lang === 'vi' ? 'on' : ''}`} onClick={() => setLang('vi')}>VI</button>
          <button type="button" className={`btn-ghost-dark ${lang === 'en' ? 'on' : ''}`} onClick={() => setLang('en')}>EN</button>
          <button type="button" className="btn-ghost-dark" title={t('keys.title')} onClick={() => window.dispatchEvent(new KeyboardEvent('keydown', { key: '?' }))}>?</button>
          <button type="button" className="btn-ghost-dark" onClick={toggle} title={t('common.theme')}>
            {resolved === 'dark' ? '☀️' : '🌙'}
          </button>
        </div>
        <button type="button" className="btn btn-primary btn-block" onClick={onNewTask}>
          {t('common.newTask')} <span className="kbd" style={{ borderColor: 'rgba(255,255,255,.4)', color: '#fff' }}>n</span>
        </button>
      </div>
    </aside>
  );
}
