# 🐸 FrogFirst – Ăn con ếch trước

App macOS gốc (SwiftUI) quản lý công việc và thời gian cá nhân theo **Eat That Frog!** và
**Time Management** của Brian Tracy, **Pareto 80/20**, **ma trận Eisenhower** và **Pomodoro**.
Giao việc, lập kế hoạch ngày, gợi ý và tìm ý tưởng bằng **Claude Code CLI** hoặc **Antigravity** đã cài sẵn trên Mac.

Một app duy nhất: không Docker, không database server, không bridge. Dữ liệu là SwiftData (SQLite) cục bộ.

## Cài đặt

Yêu cầu: macOS 15+ (đang dùng trên macOS 27), Xcode (Swift 6).

```bash
cd ~/Desktop/Projects/FrogFirst/macos
swift test                    # 42 unit test của phần logic (FrogCore)
./macos/scripts/make-app.sh       # build release → ~/Applications/FrogFirst.app (ký ad-hoc, chạy cục bộ)
open ~/Applications/FrogFirst.app
```

Lần đầu: **Cài đặt → Dữ liệu → Tạo dữ liệu mẫu** để xem thử (xoá được bằng nút "Xoá dữ liệu mẫu").
Bật **Mở FrogFirst khi đăng nhập** và **🔔 Cho phép thông báo** trong nhóm Pomodoro.

Dữ liệu: `~/Library/Application Support/FrogFirst/` (`FrogFirst.store`, `settings.json`, `pomodoro.json`).

## Kiến trúc

| Phần | Vị trí | Ghi chú |
|---|---|---|
| Logic thuần | `macos/Sources/FrogCore` | Ưu tiên/Pareto/Eisenhower/con ếch, Pomodoro state machine, báo cáo tuần, lịch tuần, backup JSON, prompt & chuẩn hoá kết quả AI. Có test (`swift test`). |
| App | `macos/Sources/FrogFirst` | SwiftUI + SwiftData, Swift Charts, menu bar, thông báo hệ thống. |
| AI | `Support/AIRunner.swift` | Gọi thẳng `claude` / `agy` bằng `Process`, nhóm tiến trình riêng (huỷ được cả cây), tối đa 3 lượt song song, timeout 60 phút, giữ 512 KB log cuối. |

## Nguyên tắc → tính năng

| Nguyên tắc | Trong app |
|---|---|
| Eat That Frog | 🐸 Con ếch của ngày, gợi ý ếch (A → rank → giá trị), Frog Mode toàn cửa sổ (tập trung sâu 90′ hoặc Pomodoro) |
| ABCDE | Nhãn + thứ hạng, danh sách ABCDE trên Hôm nay, thêm nhanh theo chữ cái |
| 80/20 | Giá trị = impact/effort × trọng số mục tiêu × trọng số ABCDE; ★ top 20%; trang Pareto; % thời gian tuần cho top 20% |
| Eisenhower | Góc tự động (gấp = hạn ≤ cuối ngày hôm nay + N ngày; quan trọng = A/B hoặc impact ≥ 7), kéo thả để ghi đè, ↺ về tự động |
| Pomodoro | State machine (25/5/15, nghỉ dài mỗi 4), menu bar `🍅 12:34`, thông báo, ghi gián đoạn, đếm 🍅 theo việc |
| Quy tắc 10/90 | Lập kế hoạch (sau 15h mặc định ngày mai), cảnh báo > 8 giờ, nhắc buổi tối |
| Time-blocking | Lịch tuần 06:00–22:00, ô 30 phút, kéo thả, khối trùng giờ chia làn |
| Salami slicing | Việc con, ✨ AI gợi ý các bước ~1 pomodoro |

## AI

| AI | Chế độ | Cách chạy |
|---|---|---|
| Claude Code (`claude`) | tự động | `claude -p --output-format text` – prompt qua stdin; chỉ đọc: `--disallowedTools Edit Write NotebookEdit Bash`; được sửa: `--permission-mode acceptEdits` |
| Antigravity CLI (`agy`) | tự động | prompt ghi ra `.frogfirst/tasks/<run>.md`, chạy `agy -p "Read the task file …"`; được sửa: `--dangerously-skip-permissions --sandbox` |
| Antigravity IDE | bán tự động | mở thư mục + file nhiệm vụ, copy prompt; xong khi có `<run>.result.md` hoặc khi bạn dán kết quả |

Mọi chỗ dùng AI (kế hoạch ngày, ✨ gợi ý, 💡 ý tưởng, 🩺 kiểm tra) đều có 2 nút **Claude** / **Antigravity**.
Kế hoạch ngày, gợi ý và ý tưởng chạy chỉ đọc trong thư mục trống `~/Library/Application Support/FrogFirst/plans`.

## An toàn

- Nội dung việc không bao giờ nằm trên dòng lệnh (stdin hoặc file), không dùng shell.
- AI chỉ làm việc trong **thư mục được phép** (mặc định `~/Desktop/Projects`, quản lý ở AI Hub). Luôn chặn `/`, `~`,
  `/System`, `/Library`, `/Applications`, `/usr`, `/private`, `~/Library`, `~/.ssh`, `~/.aws`, `~/.kube`, `~/.gnupg`, `~/.azure`.
- Thư mục nằm ngoài danh sách → khung vàng "Cho phép thư mục này & giao việc"; lỗi thư mục không bị lưu thành lượt chạy.
- Lỗi luôn hiện `exit code N` + 4 dòng cuối output + 💡 gợi ý sửa.

## Phím tắt

`n` việc mới · `f` Frog Mode · `t` Hôm nay · `k` Công việc · `w` Lịch tuần · `m` Ma trận · `8` Pareto · `g` Mục tiêu ·
`i` Ý tưởng · `p` Pomodoro · `l` Lập kế hoạch · `a` AI Hub · `r` Báo cáo · `s` Cài đặt · `?` trợ giúp · `Esc` đóng · `⌘N` việc mới.
Không kích hoạt khi đang gõ chữ hoặc đang mở hộp thoại.

## Backup

Cài đặt → Dữ liệu → Xuất / Khôi phục JSON. Định dạng `{ app: "FrogFirst", version: 1, settings, goals, tasks, timelogs, runs, ideas }`,
tương thích bản web/Windows cũ (id `_id`/`id`/`$oid`, trường lỗi được bỏ qua).

## Xử lý sự cố

| Vấn đề | Cách xử lý |
|---|---|
| Claude "Not logged in · Please run /login" | Mở Terminal: `claude` rồi `/login` (Claude CLI đăng nhập riêng, độc lập với Claude Desktop). |
| Antigravity chưa đăng nhập / hết hạn mức | Chạy `agy` một lần trong Terminal và đăng nhập; `agy usage` để xem hạn mức. |
| AI Hub báo "Chưa cài" dù đã cài | Bấm ↻ Quét lại AI. App lấy PATH từ shell đăng nhập (`zsh -il`) và thêm `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`. |
| "Operation not permitted" | Cấp quyền Desktop/Documents (hoặc Full Disk Access) cho FrogFirst trong System Settings → Privacy & Security. |
| Không có thông báo | Cài đặt → 🔔 Cho phép thông báo; kiểm tra System Settings → Notifications → FrogFirst. |
| Gemini CLI | Không còn dùng: Gemini CLI không nhận tài khoản Google cá nhân từ 18/06/2026 – dùng Antigravity (`agy`). |

Lộ trình và công thức: [docs/PLAN.md](docs/PLAN.md).
