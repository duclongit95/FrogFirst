// Pure helpers for "💡 money-making project ideas": prompt + normalisation of Claude's JSON.

const LANG = { vi: 'Vietnamese', en: 'English' };
const str = (v, max = 400) => (typeof v === 'string' ? v.trim().slice(0, max) : '');
const arr = (v, max) => (Array.isArray(v) ? v.slice(0, max) : []);
const clampInt = (v, lo, hi, dflt) => { const n = Math.round(Number(v)); return Number.isFinite(n) ? Math.min(hi, Math.max(lo, n)) : dflt; };
const oneOf = (v, list, dflt) => (list.includes(String(v ?? '').toLowerCase()) ? String(v).toLowerCase() : dflt);

export const IDEA_SCHEMA = `{ "ideas": [ {
  "title": "short name",
  "pitch": "1–2 sentences: what it is and who pays",
  "fit": "why it fits ME (my skills / time / goals)",
  "revenueModel": "how money comes in, with a realistic price point",
  "potential": "low|medium|high",
  "effort": "s|m|l",
  "hoursPerWeek": 5,
  "timeToFirstRevenue": "e.g. 4–6 weeks",
  "startupCost": "e.g. ~0 / under 5 million VND",
  "firstSteps": ["verb-first step ~1–2 pomodoros", "…3–5 steps"],
  "risks": ["…"]
} ] }`;

/**
 * @param {object} p
 * @param {string} [p.profile]   user's own description: skills, hours/week, budget, interests, constraints
 * @param {string[]} [p.keyAreas]
 * @param {object[]} [p.goals]   { title, status, horizon }
 * @param {string[]} [p.doneTitles] recently completed task titles
 * @param {string[]} [p.avoid]   titles of ideas already saved / dismissed / converted
 * @param {string} [p.focus]     optional direction for this round
 * @param {number} [p.count]
 * @param {string} [p.language]
 */
export function buildIdeasPrompt({ profile = '', keyAreas = [], goals = [], doneTitles = [], avoid = [], focus = '', count = 5, language = 'vi' }) {
  const n = clampInt(count, 1, 8, 5);
  const data = {
    profile: str(profile, 3000) || undefined,
    keyResultAreas: keyAreas.slice(0, 20),
    currentGoals: goals.filter((g) => g.status === 'active').slice(0, 30).map((g) => ({ title: g.title, horizon: g.horizon })),
    achievedGoals: goals.filter((g) => g.status === 'achieved').slice(0, 20).map((g) => g.title),
    recentlyCompletedTasks: doneTitles.slice(0, 60),
    alreadySuggested_doNotRepeat: avoid.slice(0, 80),
    focusForThisRound: str(focus, 500) || undefined,
  };
  return [
    `I have free time and want to start a new side project to EARN MONEY. Suggest ${n} concrete, realistic project ideas for me.`,
    '',
    'Rules:',
    '- Base them on my profile, skills shown by my goals and completed tasks, and my key result areas. Prefer ideas that reuse what I already know.',
    '- Each idea must be doable by one person part-time, legal and ethical, with a clear paying customer and a realistic first-revenue path.',
    '- Mix quick wins (low cost, first revenue in weeks) and bigger bets. Be specific: name the niche, the offer and a price point.',
    '- Do not repeat or lightly reword anything in alreadySuggested_doNotRepeat, and do not duplicate my current goals.',
    '- firstSteps: 3–5 concrete next actions, each starting with a verb, small enough for 1–2 pomodoros.',
    `- Write all text in ${LANG[language] || LANG.vi}. Be concise and honest about risks.`,
    '- Do not read or change any other files and do not run commands. Reply with ONLY this JSON (no prose before or after):',
    IDEA_SCHEMA,
    '',
    '```json',
    JSON.stringify(data),
    '```',
  ].join('\n');
}

/** Turn Claude's JSON into safe idea objects (drops empties and duplicates). */
export function normalizeIdeas(raw, { max = 8, avoid = [] } = {}) {
  const list = Array.isArray(raw) ? raw : arr(raw?.ideas, 20);
  const seen = new Set(avoid.map((t) => t.trim().toLowerCase()));
  const out = [];
  for (const it of list) {
    const title = str(it?.title, 140);
    if (!title || seen.has(title.toLowerCase())) continue;
    seen.add(title.toLowerCase());
    out.push({
      title,
      pitch: str(it.pitch, 600),
      fit: str(it.fit, 600),
      revenueModel: str(it.revenueModel, 600),
      potential: oneOf(it.potential, ['low', 'medium', 'high'], 'medium'),
      effort: oneOf(it.effort, ['s', 'm', 'l'], 'm'),
      hoursPerWeek: clampInt(it.hoursPerWeek, 1, 60, null),
      timeToFirstRevenue: str(it.timeToFirstRevenue, 80),
      startupCost: str(it.startupCost, 120),
      firstSteps: arr(it.firstSteps, 6).map((s) => str(typeof s === 'string' ? s : s?.title, 200)).filter(Boolean),
      risks: arr(it.risks, 5).map((s) => str(s, 200)).filter(Boolean),
    });
    if (out.length >= max) break;
  }
  return out;
}
