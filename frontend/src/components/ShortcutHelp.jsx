import { Modal } from './Dialogs.jsx';
import { NAV } from '../lib/nav.js';
import { useI18n } from '../i18n/index.jsx';

export default function ShortcutHelp({ onClose }) {
  const { t } = useI18n();
  const rows = [
    ['n', t('keys.newTask')], ['f', t('keys.frog')], ...NAV.map((x) => [x.shortcut, t(`nav.${x.key}`)]), ['?', t('keys.help')], ['Esc', t('keys.esc')],
  ];
  return (
    <Modal title={`⌨️ ${t('keys.title')}`} onClose={onClose} width={480}>
      <table className="table keys-table"><tbody>
        {rows.map(([k, label]) => <tr key={k}><td><kbd className="kbd-key">{k}</kbd></td><td>{label}</td></tr>)}
      </tbody></table>
      <p className="faint" style={{ marginBottom: 0 }}>{t('keys.note')}</p>
    </Modal>
  );
}
