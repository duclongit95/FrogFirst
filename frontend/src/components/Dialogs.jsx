import { useEffect } from 'react';
import { useUI } from '../lib/ui.jsx';
import { useI18n } from '../i18n/index.jsx';

export function ConfirmDialog() {
  const { confirmState, settleConfirm } = useUI();
  const { t } = useI18n();
  useEffect(() => {
    if (!confirmState) return undefined;
    const onKey = (e) => { if (e.key === 'Escape') { e.stopPropagation(); settleConfirm(false); } };
    window.addEventListener('keydown', onKey, true);
    return () => window.removeEventListener('keydown', onKey, true);
  }, [confirmState]); // eslint-disable-line react-hooks/exhaustive-deps
  if (!confirmState) return null;
  return (
    <div className="modal-backdrop" onClick={() => settleConfirm(false)}>
      <div className="modal" role="alertdialog" aria-modal="true" onClick={(e) => e.stopPropagation()}>
        <p style={{ marginTop: 0, whiteSpace: 'pre-wrap' }}>{confirmState.message}</p>
        <div className="modal-actions">
          <button type="button" className="btn" onClick={() => settleConfirm(false)}>{t('common.cancel')}</button>
          <button type="button" autoFocus className={`btn ${confirmState.danger ? 'btn-danger-solid' : 'btn-primary'}`} onClick={() => settleConfirm(true)}>
            {confirmState.okLabel || t('common.confirm')}
          </button>
        </div>
      </div>
    </div>
  );
}

export function Toasts() {
  const { toasts } = useUI();
  return (
    <div className="toasts" aria-live="polite">
      {toasts.map((x) => <div key={x.id} className={`toast toast-${x.kind}`}>{x.message}</div>)}
    </div>
  );
}

/** Generic modal shell. */
export function Modal({ title, onClose, children, width = 520 }) {
  useEffect(() => {
    const onKey = (e) => { if (e.key === 'Escape') onClose(); };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [onClose]);
  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal" style={{ width }} role="dialog" aria-modal="true" onClick={(e) => e.stopPropagation()}>
        {title && <h2 style={{ marginBottom: 12 }}>{title}</h2>}
        {children}
      </div>
    </div>
  );
}
