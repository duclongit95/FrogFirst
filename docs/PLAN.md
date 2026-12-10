# FrogFirst – native macOS roadmap

FrogFirst is now a single native SwiftUI app (`macos/`). The former web version
(React + Express + MongoDB in Docker + host AI bridge) was removed on 2026-12-11; it is in git history.

## Architecture
- `macos/Sources/FrogCore` – pure logic, no UI/storage, covered by Swift Testing (`swift test`).
- `macos/Sources/FrogFirst` – SwiftUI app; SwiftData store in `~/Library/Application Support/FrogFirst/`.
- AI: the app runs the `claude` and `agy` CLIs directly with `Process` (prompt via stdin/file, never argv).
- `macos/scripts/make-app.sh` builds `FrogFirst.app` (ad-hoc signed, not sandboxed) into `~/Applications`.

## Phases
1. ✅ Foundation: SwiftPM package, FrogCore logic + tests, SwiftData models, JSON backup export/import, app shell, i18n vi/en.
2. ✅ Main pages: Today, Tasks (+ drawer), Goals, Matrix, Pareto, Planning, Reports, Frog Mode, manual timer, sample data.
3. ✅ Pomodoro + menu bar extra + notifications, launch at login.
4. ✅ Native AI runner (claude / agy / Antigravity IDE), AI Hub, delegation, allowed folders.
5. ✅ AI review & day plan, ✨ assist, 💡 ideas – every AI action offers Claude or Antigravity.
6. ✅ Week calendar (time-blocking), evening reminder, keyboard shortcuts.
7. ✅ Polish, README, full UI check.

## Formulas
- value = impact / effort × goalWeight (P1 1.0, P2 1.25, P3 1.5, none 0.9) × abcdeWeight (A 1.5, B 1.15, C 0.8, D 0.6, E 0.3)
- Top 20%: ceil(20% × open top-level tasks), min 1, by value desc.
- Urgent: dueDate ≤ end of (today + urgentDays). Important: A/B or impact ≥ 7.
- Quadrant: E→Q4, D→Q3, else urgent+important Q1, important Q2, urgent Q3, else Q4; manual override wins.
- Frog: open A tasks by ABCDE → rank → value; else top value of the vital few.
