import Foundation
import SwiftData
import FrogCore

// Sample data for an infrastructure / M365 / Kubernetes context. Everything is flagged `sample`.
extension AppStore {
    var sampleCounts: (tasks: Int, goals: Int) {
        _ = revision
        let t = (try? context.fetchCount(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.sample }))) ?? 0
        let g = (try? context.fetchCount(FetchDescriptor<GoalItem>(predicate: #Predicate { $0.sample }))) ?? 0
        return (t, g)
    }

    func createSample(now: Date = Date()) {
        let today = Day.ymd(now)
        let cal = Day.calendar
        func d(_ n: Int) -> String { Day.addDays(today, n) }
        func due(_ n: Int, _ h: Int = 17) -> Date {
            cal.date(bySettingHour: h, minute: 0, second: 0, of: cal.date(byAdding: .day, value: n, to: now)!)!
        }
        func goal(_ title: String, _ horizon: String, _ kra: String, _ prio: Int, _ color: String, _ days: Int, _ desc: String = "") -> GoalItem {
            let g = GoalItem(title: title)
            g.horizon = horizon; g.keyArea = kra; g.priority = prio; g.color = color; g.deadline = due(days)
            g.details = desc; g.sample = true
            context.insert(g); return g
        }
        let gNet = goal("Nâng cấp hạ tầng mạng chi nhánh", "quarter", "Hạ tầng mạng", 3, "#3FA34D", 60,
                        "Thay core switch, chuẩn hoá VLAN, giám sát Zabbix đầy đủ.")
        let gM365 = goal("Tự động hoá Microsoft 365 bằng Graph API", "quarter", "Microsoft 365", 2, "#2563EB", 75,
                         "Onboarding/offboarding tự động, báo cáo license hàng tuần.")
        let gK8s = goal("Học Kubernetes – thi CKA", "year", "Học tập", 2, "#8B5CF6", 180, "Lab tại nhà với k3s, 5 giờ/tuần.")
        let gSec = goal("Tăng cường giám sát bảo mật (SOC)", "month", "Bảo mật", 3, "#DC2626", 25)

        func task(_ title: String, _ g: GoalItem?, _ abcde: Abcde?, rank: Int? = nil, impact: Int = 5, effort: Int = 5,
                  est: Int? = nil, due dueIn: Int? = nil, planned: String? = nil, frog: String? = nil,
                  consequence: String = "", kra: String? = nil, parent: TaskItem? = nil,
                  done: Date? = nil) -> TaskItem {
            let t = TaskItem(title: title)
            t.goalId = g?.uid; t.keyArea = kra ?? g?.keyArea ?? ""; t.abcde = abcde; t.abcdeRank = rank
            t.impact = impact; t.effort = effort; t.estimateMin = est; t.dueDate = dueIn.map { due($0) }
            t.plannedDate = planned; t.frogDate = frog; t.consequence = consequence; t.parentId = parent?.uid
            if let done { t.status = .done; t.completedAt = done }
            t.sample = true
            context.insert(t); return t
        }
        let core = task("Lập kế hoạch thay core switch chi nhánh Q1", gNet, .A, rank: 1, impact: 9, effort: 6, est: 120, due: 1,
                        planned: today, frog: today, consequence: "Downtime kéo dài nếu switch cũ hỏng, không có phương án thay thế.")
        let offboard = task("Viết script PowerShell offboarding qua Microsoft Graph", gM365, .A, rank: 2, impact: 8, effort: 5, est: 150,
                            due: 4, planned: today, consequence: "Tài khoản nghỉ việc còn quyền truy cập dữ liệu.")
        _ = task("Rà soát cảnh báo Wazuh mức cao tuần này", gSec, .A, rank: 3, impact: 8, effort: 3, est: 60, due: 0, planned: today)
        let vlan = task("Chuẩn hoá VLAN và tài liệu IP plan", gNet, .B, rank: 1, impact: 7, effort: 6, est: 180, due: 10)
        _ = task("Dashboard Grafana cho băng thông WAN", gNet, .B, rank: 2, impact: 6, effort: 4, est: 90)
        _ = task("Báo cáo license M365 tự động hàng tuần", gM365, .B, rank: 3, impact: 6, effort: 3, est: 75, planned: d(1))
        _ = task("Lab k3s: dựng cluster 3 node trên Mac", gK8s, .B, rank: 4, impact: 7, effort: 5, est: 120, planned: d(2))
        let cka = task("Đọc chương Networking & Services (CKA)", gK8s, .C, impact: 5, effort: 3, est: 50)
        _ = task("Cập nhật firmware Fortigate", gSec, .C, impact: 6, effort: 2, est: 45, due: 2)
        let wifi = task("Trả lời ticket đổi mật khẩu Wi-Fi khách", nil, .D, impact: 2, effort: 1, est: 15, due: 1, kra: "Hạ tầng mạng")
        _ = task("Tổng hợp log Teams Room tháng trước", gM365, .D, impact: 3, effort: 3, est: 40)
        _ = task("Dọn thư mục chia sẻ cũ trên NAS", nil, .E, impact: 2, effort: 4, est: 60)
        let backup = task("Kiểm tra backup cấu hình switch", gNet, .B, impact: 7, effort: 2, est: 30, planned: d(-1), frog: d(-1),
                          done: due(-1, 10))
        let mfa = task("Bật MFA cho nhóm Finance", gSec, .A, impact: 9, effort: 3, est: 60, planned: d(-2), frog: d(-2), done: due(-2, 11))

        for (i, s) in ["Kiểm kê port đang dùng trên switch cũ", "So sánh 2 model switch thay thế", "Viết kế hoạch rollback"].enumerated() {
            task(s, gNet, .A, est: 25, parent: core).order = Double(i)
        }
        task("Đăng ký app registration với quyền User.ReadWrite.All", gM365, .A, est: 25, parent: offboard, done: now).order = 0
        task("Viết hàm thu hồi license và chặn đăng nhập", gM365, .A, est: 50, parent: offboard).order = 1

        func log(_ daysAgo: Int, _ h: Int, _ mins: Int, _ t: TaskItem, _ kind: LogKind = .free, done: Bool = false, interruptions: Int = 0) {
            let start = due(-daysAgo, h)
            let l = TimeLogItem(taskId: t.uid, start: start)
            l.end = start.addingTimeInterval(Double(mins) * 60); l.kind = kind
            l.pomodoroCompleted = done; l.interruptions = interruptions
            context.insert(l)
        }
        log(1, 8, 25, backup, .pomodoro, done: true)
        log(1, 9, 50, vlan)
        log(1, 14, 25, offboard, .pomodoro, done: true, interruptions: 1)
        log(2, 8, 60, mfa, .focus)
        log(2, 10, 30, wifi)
        log(2, 15, 45, cka)
        backup.pomodoros = 1; offboard.pomodoros = 1
        // sample projects
        let pM365 = ProjectItem(name: "M365 automation scripts")
        pM365.details = "Script PowerShell / Microsoft Graph cho onboarding, offboarding và báo cáo license."
        pM365.folder = "~/Desktop/Projects/m365-scripts"; pM365.risk = "production"; pM365.color = "#2563EB"; pM365.icon = "☁️"
        pM365.notes = "## Quy ước\n- PowerShell 7, module `Microsoft.Graph`\n- Xác thực app-only bằng certificate, không dùng client secret\n- Luôn hỗ trợ `-WhatIf`, ghi log ra `logs/`\n- Không chạy trên tenant thật khi chưa test ở tenant dev"
        pM365.goalId = gM365.uid; pM365.sample = true
        pM365.links = ["https://learn.microsoft.com/graph/powershell/get-started"]
        context.insert(pM365)
        let pLab = ProjectItem(name: "Homelab k3s")
        pLab.details = "Cluster k3s 3 node để luyện CKA."
        pLab.folder = "~/Desktop/Projects/homelab-k3s"; pLab.risk = "lab"; pLab.color = "#8B5CF6"; pLab.icon = "🎓"
        pLab.notes = "- Dùng multipass trên Mac\n- Ghi lại mọi lệnh vào `NOTES.md`"
        pLab.goalId = gK8s.uid; pLab.sample = true
        context.insert(pLab)
        for t in [offboard] { t.projectId = pM365.uid }
        for t in all(TaskItem.self) where t.sample && (t.goalId == gM365.uid) { t.projectId = pM365.uid }
        for t in all(TaskItem.self) where t.sample && (t.goalId == gK8s.uid) { t.projectId = pLab.uid }
        let m1 = MilestoneItem(projectId: pM365.uid, title: "Offboarding chạy thử ở tenant dev"); m1.due = due(7)
        let m2 = MilestoneItem(projectId: pM365.uid, title: "Go-live offboarding"); m2.due = due(21); m2.order = 1
        context.insert(m1); context.insert(m2)
        let lg = ProjectLogItem(projectId: pM365.uid); lg.kind = "note"
        lg.body = "Đã chốt: dùng certificate thay cho client secret; log JSON theo ngày."
        context.insert(lg)
        for kra in ["Hạ tầng mạng", "Microsoft 365", "Bảo mật", "Học tập"] where !settings.keyAreas.contains(kra) { settings.keyAreas.append(kra) }
        save()
        revision += 1
    }

    /// Deletes sample tasks (with sub-tasks, logs, runs) and sample goals; real tasks on sample goals are unlinked.
    func deleteSample() -> (tasks: Int, goals: Int) {
        let tasks = all(TaskItem.self)
        var ids = Set(tasks.filter(\.sample).map(\.uid))
        var changed = true
        while changed {
            changed = false
            for t in tasks where !ids.contains(t.uid) && t.parentId.map(ids.contains) == true { ids.insert(t.uid); changed = true }
        }
        let goalIds = Set(all(GoalItem.self).filter(\.sample).map(\.uid))
        for p in all(ProjectItem.self) where p.sample { deleteProject(p) }
        for t in tasks {
            if ids.contains(t.uid) { context.delete(t) } else if let g = t.goalId, goalIds.contains(g) { t.goalId = nil }
        }
        for l in all(TimeLogItem.self) where l.taskId.map(ids.contains) == true { context.delete(l) }
        for r in all(AgentRunItem.self) where r.taskId.map(ids.contains) == true { context.delete(r) }
        for i in all(IdeaItem.self) where i.goalId.map(goalIds.contains) == true { i.goalId = nil }
        for g in all(GoalItem.self) where goalIds.contains(g.uid) { context.delete(g) }
        save()
        revision += 1
        return (ids.count, goalIds.count)
    }
}
