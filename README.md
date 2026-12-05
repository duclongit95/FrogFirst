# 🐸 FrogFirst

**Ăn con ếch trước** – web app cá nhân quản lý công việc & thời gian theo *Eat That Frog!*, nguyên tắc 80/20, ma trận Eisenhower và Pomodoro. Chạy trên macOS với Docker Desktop.

> README đầy đủ sẽ được hoàn thiện ở giai đoạn 7. Lộ trình và công thức: [docs/PLAN.md](docs/PLAN.md).

## Khởi động nhanh

```bash
cd ~/Desktop/Projects/FrogFirst
./scripts/setup.sh          # tạo .env (token ngẫu nhiên) + docker compose up -d --build
open http://127.0.0.1:8080
```

## Phát triển

```bash
cd backend && npm install && npm test      # unit test logic ưu tiên
cd frontend && npm install && npm run dev  # Vite dev server :5173, proxy /api -> :4000
```
