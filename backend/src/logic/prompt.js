// Pure prompt builder for delegating a task to an AI agent.

const LANG_NAME = { vi: 'Vietnamese (tiếng Việt)', en: 'English' };

/**
 * @param {object} p
 * @param {object} p.task  task (title, description, consequence, dueDate, keyArea, abcde)
 * @param {object} [p.goal]
 * @param {object[]} [p.steps] sub-tasks
 * @param {string} [p.note] extra instructions from the user
 * @param {string} [p.language] 'vi' | 'en'
 * @param {boolean} [p.allowWrite]
 * @param {string} [p.workdir]
 */
export function buildDelegatePrompt({ task, goal = null, steps = [], note = '', language = 'vi', allowWrite = false, workdir = '' }) {
  const lines = [];
  lines.push(`# Task: ${task.title}`);
  lines.push('');
  if (goal) lines.push(`- Goal: ${goal.title}${goal.description ? ` — ${goal.description}` : ''}`);
  if (task.keyArea || goal?.keyArea) lines.push(`- Key result area: ${task.keyArea || goal.keyArea}`);
  if (task.dueDate) lines.push(`- Due: ${new Date(task.dueDate).toISOString().slice(0, 10)}`);
  if (task.abcde) lines.push(`- Priority (ABCDE): ${task.abcde}`);
  if (task.consequence) lines.push(`- Consequence if not done: ${task.consequence}`);
  if (task.description?.trim()) { lines.push('', '## Description', task.description.trim()); }
  const open = steps.filter((s) => s.status !== 'done' && s.status !== 'archived');
  if (open.length) { lines.push('', '## Steps'); open.forEach((s, i) => lines.push(`${i + 1}. ${s.title}`)); }
  if (note?.trim()) { lines.push('', '## Additional instructions', note.trim()); }
  lines.push('', '## Rules');
  lines.push(`- Work only inside the working folder${workdir ? ` (${workdir})` : ''}. Do not read or change anything outside it.`);
  lines.push('- Never run destructive commands (rm -rf, git reset --hard, force push, dropping databases, deleting user data).');
  lines.push(allowWrite
    ? '- You may create and edit files in the working folder. Keep changes minimal and focused on this task.'
    : '- Read-only: do NOT modify any files. Analyse and propose changes instead.');
  lines.push('- Finish with a short summary: what you did, what is left, and anything the user must check.');
  lines.push(`- Reply in ${LANG_NAME[language] || LANG_NAME.vi}.`);
  return lines.join('\n');
}
