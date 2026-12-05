const LETTERS = ['A', 'B', 'C', 'D', 'E'];
/** ABCDE → rank → value desc → order. Mirrors backend compareAbcde. */
export function compareTasks(a, b) {
  const la = LETTERS.indexOf(a.abcde); const lb = LETTERS.indexOf(b.abcde);
  const ia = la === -1 ? 9 : la; const ib = lb === -1 ? 9 : lb;
  if (ia !== ib) return ia - ib;
  const ra = a.abcdeRank ?? Infinity; const rb = b.abcdeRank ?? Infinity;
  if (ra !== rb) return ra - rb;
  return (b.value ?? 0) - (a.value ?? 0) || (a.order ?? 0) - (b.order ?? 0);
}
