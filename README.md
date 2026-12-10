# 🐸 FrogFirst – Ăn con ếch trước

App macOS gốc (SwiftUI) quản lý công việc và thời gian theo *Eat That Frog!*, Pareto 80/20,
ma trận Eisenhower và Pomodoro, có giao việc / lập kế hoạch bằng Claude Code CLI và Antigravity CLI.

## Build & cài
```bash
cd macos
swift test                    # chạy unit test
./scripts/make-app.sh         # build bản release → ~/Applications/FrogFirst.app
```
Yêu cầu: macOS 15+, Xcode (Swift 6). Dữ liệu nằm ở `~/Library/Application Support/FrogFirst/`.

Lộ trình và công thức: [docs/PLAN.md](docs/PLAN.md).
