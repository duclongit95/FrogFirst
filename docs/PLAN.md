# FrogFirst – native macOS roadmap

FrogFirst is now a single native SwiftUI app (`macos/`). The former web version
(React + Express + MongoDB in Docker + host AI bridge) was removed on 2026-12-11; it is in git history.

## Architecture
- `macos/Sources/FrogCore` – pure logic, no UI/storage, covered by Swift Testing (`swift test`).
- `macos/Sources/FrogFirst` – SwiftUI app; SwiftData store in `data/` inside the project folder (`backups/` for automatic/manual JSON backups).
- AI: the app runs three CLIs directly with `Process` — `claude`, `agy` and `devin` (plus Antigravity IDE handoff). Prompts are never passed in argv (`claude` reads stdin; `agy` and `devin` read `.frogfirst/tasks/<run>.md`). Write isolation uses `--disallowedTools` / `--permission-mode acceptEdits` for `claude`, `/usr/bin/sandbox-exec` for `agy`, and `--permission-mode auto` / `accept-edits` for `devin`. The default automatic CLI (`aiAutoAgent`) and the models (`aiPlanModel`, `devinModel` = `swe-2-1-max`) are configurable in Settings.
- `macos/scripts/make-app.sh` builds `FrogFirst.app` (ad-hoc signed, not sandboxed) into `~/Applications`.

## Phases
1. ✅ Foundation: SwiftPM package, FrogCore logic + tests, SwiftData models, JSON backup export/import, app shell, i18n vi/en.
2. ✅ Main pages: Today, Tasks (+ drawer), Goals, Matrix, Pareto, Planning, Reports, Frog Mode, manual timer, sample data.
3. ✅ Pomodoro + menu bar extra + notifications, launch at login.
4. ✅ Native AI runner (`claude` / `agy` / `devin` / Antigravity IDE), AI Hub, delegation, allowed folders.
5. ✅ AI review & day plan, ✨ assist, 💡 ideas – every AI action offers Claude, Antigravity or Devin.
6. ✅ Week calendar (time-blocking), evening reminder, keyboard shortcuts.
7. ✅ Polish, README, full UI check.

## Formulas
- value = impact / effort × goalWeight (P1 1.0, P2 1.25, P3 1.5, none 0.9) × abcdeWeight (A 1.5, B 1.15, C 0.8, D 0.6, E 0.3)
- Top 20%: ceil(20% × open top-level tasks), min 1, by value desc.
- Urgent: dueDate ≤ end of (today + urgentDays). Important: A/B or impact ≥ 7.
- Quadrant: E→Q4, D→Q3, else urgent+important Q1, important Q2, urgent Q3, else Q4; manual override wins.
- Frog: open A tasks by ABCDE → rank → value; else top value of the vital few.

## Workday & Daily Plan Suggestion
- Next workday (`Day.nextWorkday`): Mon–Thu advance by 1 day; Friday, Saturday, and Sunday all advance to the next Monday.
- Scope (`DailyPlan.suggest`): considers open top-level tasks (`status.isOpen && parent == nil`) for a target `date` and `capacityMin` (default 360 min); returns `frog`, `main`, `carryover`, and `remaining`.
- Ordering:
  1. Already scheduled for `date` (`frogDate == date` first, then `plannedDate == date`).
  2. Due or overdue (overdue → due on `date` → when `date` is Friday, due on the upcoming Saturday/Sunday before the next workday).
  3. Carryover from earlier days (`plannedDate < date` or `frogDate < date`, not rescheduled to `date`).
  4. ABCDE (`A → B → C → unlabelled`) → `abcdeRank` asc → `value` desc.
- D/E exclusion: tasks in group D or E are never auto-suggested into `frog` or `main` (they stay in `remaining`, and in `carryover` if left over from an earlier day; manual `plannedDate`/`frogDate` on `date` is respected without auto-picking D/E as frog).
- Budgeting & metadata: missing or non-positive estimates fall back to 30 min (`usedDefaultEstimate`); when `capacityMin > 0`, the top eligible task is picked as `frog` (flagging `isOverCapacity` if `plannedMinutes > capacityMin`), and remaining eligible tasks fill `main` within `capacityMin` while overflow lands in `remaining` (`overCapacity`). Each item carries a short `reason` and sets `dueOnWeekend` whenever `dueDate` falls on Saturday or Sunday.
