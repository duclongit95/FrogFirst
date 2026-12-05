# FrogFirst – Roadmap & formulas

## Roadmap
| Phase | Scope | Status |
|---|---|---|
| 1 | Skeleton: logo, Docker Compose, models, priority logic + tests, frontend shell + i18n + dark mode | ✅ |
| 2 | Today, Tasks (drawer), Goals, Matrix, Pareto, Planning, Reports; timer; Frog Mode; sample data; JSON export/import | ✅ |
| 3 | Pomodoro (backend state machine), global timer bar, notifications | ✅ |
| 4 | Host AI Bridge for macOS + bridge.sh + LaunchAgent; AI Hub; delegation; allowed roots + folder picker | ⏳ |
| 5 | Claude daily review & plan; ✨ Claude assist per task; 🩺 Claude CLI check | ⏳ |
| 6 | Week time-blocking, evening reminder, keyboard shortcuts, PWA | ⏳ |
| 7 | README, full test run, build, end-to-end check | ⏳ |

## Environment decisions (Mac of Long Tran, Dec 2026)
- Project lives in `~/Desktop/Projects/FrogFirst`; `BRIDGE_ALLOWED_ROOTS=~/Desktop/Projects`.
- Only `claude` CLI is installed today; codex / agy / gemini / Ollama / LM Studio / ChatGPT / Antigravity are detected but absent.
- Microsoft 365 Copilot integration dropped (only a shim app is installed).

## Formulas (backend/src/logic/priority.js)
- **Value** = `impact / effort × goalWeight × abcdeWeight`
  - goalWeight: priority 1 → 1.0, 2 → 1.25, 3 → 1.5; no goal → 0.9
  - abcdeWeight: A 1.5, B 1.15, C 0.8, D 0.6, E 0.3; unlabelled → 1.0
  - impact/effort default 5, clamped to 1–10
- **Top 20%** = `max(1, ceil(0.2 × n))` open top-level tasks by value desc (★).
- **Urgent**: `dueDate ≤ end of day (today + urgentDays)`; overdue counts as urgent.
- **Important**: label A or B, or impact ≥ 7.
- **Quadrant**: E → Q4, D → Q3; else urgent+important → Q1, important → Q2, urgent → Q3, else Q4.
  `effectiveQuadrant = quadrant ?? suggested`.
- **Frog suggestion**: open A tasks by ABCDE → rank → value; fallback to highest-value top-20% task.
- **Pareto curve**: cumulative value % over open top-level tasks sorted by value.
