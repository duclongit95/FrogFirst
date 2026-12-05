// HTTP client for the Host AI Bridge running on the Mac (outside Docker).
import { AppError } from './errors.js';

const URL_BASE = (process.env.BRIDGE_URL || 'http://host.docker.internal:7777').replace(/\/+$/, '');
const TOKEN = process.env.BRIDGE_TOKEN || '';

export const bridgeUrl = () => URL_BASE;

/**
 * Call the bridge. Bridge errors keep their status/code/extra (e.g. outside_roots with workdir/allowable);
 * a bridge that cannot be reached becomes 503 bridge_offline.
 */
export async function bridge(method, path, body, { timeoutMs = 15000 } = {}) {
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), timeoutMs);
  let res;
  try {
    res = await fetch(`${URL_BASE}${path}`, {
      method,
      headers: { Authorization: `Bearer ${TOKEN}`, ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}) },
      body: body !== undefined ? JSON.stringify(body) : undefined,
      signal: ctl.signal,
    });
  } catch (err) {
    const reason = err.name === 'AbortError' ? 'timed out' : (err.cause?.code || err.message);
    throw new AppError(503, 'bridge_offline', `AI bridge is not reachable at ${URL_BASE} (${reason}). Start it on the Mac: ./scripts/bridge.sh start`, { bridgeUrl: URL_BASE });
  } finally {
    clearTimeout(timer);
  }
  const text = await res.text();
  let data;
  try { data = text ? JSON.parse(text) : {}; } catch { data = { error: text }; }
  if (!res.ok) {
    const { error, code, ...extra } = data || {};
    const status = res.status === 401 ? 502 : res.status;
    const msg = res.status === 401 ? 'Bridge rejected the token – BRIDGE_TOKEN in .env must match for both backend and bridge (restart both)' : (error || `Bridge HTTP ${res.status}`);
    throw new AppError(status, code || 'bridge_error', msg, extra);
  }
  return data;
}
