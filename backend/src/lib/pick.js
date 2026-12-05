/** Copy only whitelisted keys that are present in `src`. */
export function pick(src = {}, keys) {
  const out = {};
  for (const k of keys) if (Object.prototype.hasOwnProperty.call(src, k)) out[k] = src[k];
  return out;
}
