// Pure helpers for the week time-blocking calendar (unit-tested with node --test).

export const DAY_START = 6 * 60; // 06:00
export const DAY_END = 22 * 60; // 22:00
export const SLOT = 30;

export function hmToMin(hm) {
  const m = /^(\d{1,2}):(\d{2})$/.exec(hm || '');
  return m ? Number(m[1]) * 60 + Number(m[2]) : null;
}
export function minToHm(min) {
  const m = Math.max(0, Math.min(24 * 60 - 1, Math.round(min)));
  return `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`;
}

/** Duration for a dropped task: its estimate rounded UP to a multiple of 30 min (min 30). */
export function blockDuration(estimateMin) {
  const e = Number(estimateMin);
  return Number.isFinite(e) && e > 0 ? Math.ceil(e / SLOT) * SLOT : SLOT;
}

/**
 * Time block for a drop at `startMin`. Keeps `durationMin`, but never past DAY_END
 * (the block is shortened, minimum one slot).
 */
export function dropBlock(startMin, durationMin) {
  const start = Math.max(DAY_START, Math.min(DAY_END - SLOT, Math.floor(startMin / SLOT) * SLOT));
  const end = Math.min(DAY_END, start + Math.max(SLOT, durationMin));
  return { start: minToHm(start), end: minToHm(end) };
}

/**
 * Assign side-by-side lanes to overlapping blocks of ONE day.
 * Input: [{ id, start: 'HH:mm', end: 'HH:mm', ... }]
 * Output: same objects + { startMin, endMin, lane, lanes } where `lanes` is the lane count of its overlap cluster.
 */
export function layoutDay(blocks) {
  const items = blocks
    .map((b) => ({ ...b, startMin: hmToMin(b.start), endMin: hmToMin(b.end) }))
    .filter((b) => b.startMin != null && b.endMin != null)
    .map((b) => (b.endMin <= b.startMin ? { ...b, endMin: b.startMin + SLOT } : b))
    .sort((a, b) => a.startMin - b.startMin || b.endMin - a.endMin);

  const out = [];
  let cluster = [];
  let clusterEnd = -1;
  const flush = () => {
    const laneEnds = [];
    for (const it of cluster) {
      let lane = laneEnds.findIndex((end) => end <= it.startMin);
      if (lane === -1) { lane = laneEnds.length; laneEnds.push(it.endMin); } else laneEnds[lane] = it.endMin;
      it.lane = lane;
    }
    for (const it of cluster) it.lanes = laneEnds.length;
    out.push(...cluster);
    cluster = [];
  };
  for (const it of items) {
    if (cluster.length && it.startMin >= clusterEnd) { flush(); clusterEnd = -1; }
    cluster.push(it);
    clusterEnd = Math.max(clusterEnd, it.endMin);
  }
  if (cluster.length) flush();
  return out;
}

/** Visible geometry in slot units, clipped to the 06:00–22:00 grid (null when fully outside). */
export function blockGeometry(b) {
  const s = Math.max(DAY_START, b.startMin);
  const e = Math.min(DAY_END, b.endMin);
  if (e <= s) return null;
  return { top: (s - DAY_START) / SLOT, height: (e - s) / SLOT, clippedTop: b.startMin < DAY_START, clippedBottom: b.endMin > DAY_END };
}

/** Position (in slots) of "now" inside the grid, or null outside 06:00–22:00. */
export function nowOffset(date = new Date()) {
  const m = date.getHours() * 60 + date.getMinutes();
  return m < DAY_START || m > DAY_END ? null : (m - DAY_START) / SLOT;
}
