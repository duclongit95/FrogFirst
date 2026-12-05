# FrogFirst – Roadmap & formulas

## Roadmap
| Phase | Scope | Status |
|---|---|---|
| 1 | Skeleton: logo, Docker Compose, models, priority logic + tests, frontend shell + i18n + dark mode | ✅ |
| 2 | Today, Tasks (drawer), Goals, Matrix, Pareto, Planning, Reports; timer; Frog Mode; sample data; JSON export/import | ✅ |
| 3 | Pomodoro (backend state machine), global timer bar, notifications | ✅ |
| 4 | Host AI Bridge for macOS + bridge.sh + LaunchAgent; AI Hub; delegation; allowed roots + folder picker | ✅ |
| 5 | Claude daily review & plan; ✨ Claude assist per task; 🩺 Claude CLI check | ✅ |
| 6 | Week time-blocking, evening reminder, keyboard shortcuts, PWA | ✅ |
| 7 | README, full test run, build, end-to-end check | ⏳ |

## Environment decisions (Mac of Long Tran, Dec 2026)
- Project lives in `~/Desktop/Projects/FrogFirst`; `BRIDGE_ALLOWED_ROOTS=~/Desktop/Projects`.
- AI agents limited to **Claude Code, Antigravity CLI (agy) and Antigravity IDE** (user decision, Dec 2026);
  Codex, Gemini, ChatGPT Desktop, M365 Copilot, Ollama and LM Studio were removed from the bridge.
- agy 1.5.25 (`~/.local/bin/agy`) flags verified with `agy --help`: read-only runs use no `--mode` (`--mode plan` only
  outlines a plan without answering); write runs use `--dangerously-skip-permissions --sandbox`. Both verified on the Mac.
- AI Hub re-scans agents each time it is opened (a CLI installed after the bridge started showed up only after a rescan).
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

## macOS lessons (phase 4)
- **launchd + TCC**: a LaunchAgent whose `WorkingDirectory` or `StandardOut/ErrorPath` is inside `~/Desktop`
  fails with `last exit code = 78: EX_CONFIG` (launchd cannot open protected folders). The plist therefore uses
  `~/Library/Logs/FrogFirst` for both; node itself may then read the project on Desktop (allowed after the first prompt).
- **launchd PATH** is minimal: `bridge.sh install` writes the user's full PATH (Homebrew, ~/.local/bin, npm global, nvm) into
  `EnvironmentVariables`, otherwise `claude`/`codex`/`agy` are not found.
- `claude -p` started by launchd keeps using the user's login; `CLAUDE_CODE_OAUTH_TOKEN` is only needed if it says "Not logged in".
- Files written from the assistant's sandbox can arrive with mode 600; Dockerfiles `chmod -R a+rX` the copied sources.
- `bridge.sh start` uses `setsid` (via perl) so Ctrl+C in the launching Terminal never stops the bridge.
