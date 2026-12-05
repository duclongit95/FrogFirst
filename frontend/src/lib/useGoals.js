import { api } from './api.js';
import { useLoad } from './hooks.js';

/** Goals list + a lookup map by id. */
export function useGoals() {
  const { data, ...rest } = useLoad(() => api.get('/goals'));
  const goals = data || [];
  const byId = new Map(goals.map((g) => [g._id, g]));
  return { goals, byId, ...rest };
}
