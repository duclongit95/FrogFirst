// Small WebAudio bell – no audio files needed.
let ctx = null;

/** Call from a user gesture once so browsers allow audio later. */
export function unlockAudio() {
  try {
    ctx ||= new (window.AudioContext || window.webkitAudioContext)();
    if (ctx.state === 'suspended') ctx.resume();
  } catch { /* audio unavailable */ }
}

export function bell(kind = 'work') {
  try {
    unlockAudio();
    if (!ctx) return;
    const notes = kind === 'work' ? [880, 660, 880] : [523, 659, 784];
    notes.forEach((freq, i) => {
      const t0 = ctx.currentTime + i * 0.28;
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = 'sine';
      osc.frequency.value = freq;
      gain.gain.setValueAtTime(0.0001, t0);
      gain.gain.exponentialRampToValueAtTime(0.35, t0 + 0.02);
      gain.gain.exponentialRampToValueAtTime(0.0001, t0 + 0.6);
      osc.connect(gain).connect(ctx.destination);
      osc.start(t0);
      osc.stop(t0 + 0.65);
    });
  } catch { /* ignore */ }
}

export function notify(title, body) {
  try {
    if (!('Notification' in window)) return;
    if (Notification.permission === 'granted') new Notification(title, { body, icon: '/logo-icon.svg', tag: 'frogfirst' });
  } catch { /* ignore */ }
}

export function askNotificationPermission() {
  try { if ('Notification' in window && Notification.permission === 'default') Notification.requestPermission(); } catch { /* ignore */ }
}
