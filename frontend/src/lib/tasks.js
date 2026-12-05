// Small task helpers shared by pages.
import { api } from './api.js';
import { ymd } from './format.js';

export const ABCDE = ['A', 'B', 'C', 'D', 'E'];
export const QUADRANTS = ['Q1', 'Q2', 'Q3', 'Q4'];
export const OPEN = ['todo', 'doing', 'ai_running', 'review'];

export const patchTask = (id, patch) => api.patch(`/tasks/${id}`, patch);
export const setFrog = (id, date = ymd()) => patchTask(id, { frogDate: date });
export const toggleDone = (task) => patchTask(task._id, { status: task.status === 'done' ? 'todo' : 'done' });

/** Group tasks by ABCDE letter (+ 'none'), keeping incoming order. */
export function groupByAbcde(tasks) {
  const groups = { A: [], B: [], C: [], D: [], E: [], none: [] };
  for (const t of tasks) groups[t.abcde || 'none'].push(t);
  return groups;
}
