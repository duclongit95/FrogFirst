// Sample data tailored to an infrastructure / M365 / Kubernetes context. Everything gets sample: true.
import { Goal, Task, TimeLog, AgentRun } from '../models/index.js';
import { ymd, addDays } from './dates.js';

export async function sampleCounts() {
  const [tasks, goals] = await Promise.all([Task.countDocuments({ sample: true }), Goal.countDocuments({ sample: true })]);
  return { tasks, goals };
}

export async function createSample() {
  const today = ymd();
  const d = (n) => addDays(today, n);
  const due = (n, h = 17) => { const x = new Date(); x.setDate(x.getDate() + n); x.setHours(h, 0, 0, 0); return x; };

  const [gNet, gM365, gK8s, gSec] = await Goal.insertMany([
    { title: 'Nâng cấp hạ tầng mạng chi nhánh', horizon: 'quarter', keyArea: 'Hạ tầng mạng', priority: 3, color: '#3FA34D', deadline: due(60), sample: true,
      description: 'Thay core switch, chuẩn hoá VLAN, giám sát Zabbix đầy đủ.' },
    { title: 'Tự động hoá Microsoft 365 bằng Graph API', horizon: 'quarter', keyArea: 'Microsoft 365', priority: 2, color: '#2563EB', deadline: due(75), sample: true,
      description: 'Onboarding/offboarding tự động, báo cáo license hàng tuần.' },
    { title: 'Học Kubernetes – thi CKA', horizon: 'year', keyArea: 'Học tập', priority: 2, color: '#8B5CF6', deadline: due(180), sample: true,
      description: 'Lab tại nhà với k3s, 5 giờ/tuần.' },
    { title: 'Tăng cường giám sát bảo mật (SOC)', horizon: 'month', keyArea: 'Bảo mật', priority: 3, color: '#DC2626', deadline: due(25), sample: true },
  ]);

  const T = (o) => ({ status: 'todo', impact: 5, effort: 5, sample: true, ...o });
  const tasks = await Task.insertMany([
    T({ title: 'Lập kế hoạch thay core switch chi nhánh Q1', goal: gNet._id, keyArea: 'Hạ tầng mạng', abcde: 'A', abcdeRank: 1, impact: 9, effort: 6, estimateMin: 120,
      dueDate: due(1), plannedDate: today, frogDate: today, consequence: 'Downtime kéo dài nếu switch cũ hỏng, không có phương án thay thế.' }),
    T({ title: 'Viết script PowerShell offboarding qua Microsoft Graph', goal: gM365._id, keyArea: 'Microsoft 365', abcde: 'A', abcdeRank: 2, impact: 8, effort: 5, estimateMin: 150,
      dueDate: due(4), plannedDate: today, consequence: 'Tài khoản nghỉ việc còn quyền truy cập dữ liệu.' }),
    T({ title: 'Rà soát cảnh báo Wazuh mức cao tuần này', goal: gSec._id, keyArea: 'Bảo mật', abcde: 'A', abcdeRank: 3, impact: 8, effort: 3, estimateMin: 60, dueDate: due(0), plannedDate: today }),
    T({ title: 'Chuẩn hoá VLAN và tài liệu IP plan', goal: gNet._id, keyArea: 'Hạ tầng mạng', abcde: 'B', abcdeRank: 1, impact: 7, effort: 6, estimateMin: 180, dueDate: due(10) }),
    T({ title: 'Dashboard Grafana cho băng thông WAN', goal: gNet._id, keyArea: 'Hạ tầng mạng', abcde: 'B', abcdeRank: 2, impact: 6, effort: 4, estimateMin: 90 }),
    T({ title: 'Báo cáo license M365 tự động hàng tuần', goal: gM365._id, keyArea: 'Microsoft 365', abcde: 'B', abcdeRank: 3, impact: 6, effort: 3, estimateMin: 75, plannedDate: d(1) }),
    T({ title: 'Lab k3s: dựng cluster 3 node trên Mac', goal: gK8s._id, keyArea: 'Học tập', abcde: 'B', abcdeRank: 4, impact: 7, effort: 5, estimateMin: 120, plannedDate: d(2) }),
    T({ title: 'Đọc chương Networking & Services (CKA)', goal: gK8s._id, keyArea: 'Học tập', abcde: 'C', impact: 5, effort: 3, estimateMin: 50 }),
    T({ title: 'Cập nhật firmware Fortigate', goal: gSec._id, keyArea: 'Bảo mật', abcde: 'C', impact: 6, effort: 2, estimateMin: 45, dueDate: due(2) }),
    T({ title: 'Trả lời ticket đổi mật khẩu Wi-Fi khách', keyArea: 'Hạ tầng mạng', abcde: 'D', impact: 2, effort: 1, estimateMin: 15, dueDate: due(1) }),
    T({ title: 'Tổng hợp log Teams Room tháng trước', goal: gM365._id, keyArea: 'Microsoft 365', abcde: 'D', impact: 3, effort: 3, estimateMin: 40 }),
    T({ title: 'Dọn thư mục chia sẻ cũ trên NAS', abcde: 'E', impact: 2, effort: 4, estimateMin: 60 }),
    T({ title: 'Kiểm tra backup cấu hình switch', goal: gNet._id, keyArea: 'Hạ tầng mạng', abcde: 'B', impact: 7, effort: 2, estimateMin: 30,
      status: 'done', completedAt: due(-1, 10), plannedDate: d(-1), frogDate: d(-1) }),
    T({ title: 'Bật MFA cho nhóm Finance', goal: gSec._id, keyArea: 'Bảo mật', abcde: 'A', impact: 9, effort: 3, estimateMin: 60,
      status: 'done', completedAt: due(-2, 11), plannedDate: d(-2), frogDate: d(-2) }),
  ]);
  const [coreSwitch, offboard] = tasks;

  await Task.insertMany([
    { title: 'Kiểm kê port đang dùng trên switch cũ', parent: coreSwitch._id, goal: gNet._id, abcde: 'A', estimateMin: 25, sample: true },
    { title: 'So sánh 2 model switch thay thế', parent: coreSwitch._id, goal: gNet._id, abcde: 'A', estimateMin: 25, sample: true },
    { title: 'Viết kế hoạch rollback', parent: coreSwitch._id, goal: gNet._id, abcde: 'A', estimateMin: 25, sample: true },
    { title: 'Đăng ký app registration với quyền User.ReadWrite.All', parent: offboard._id, goal: gM365._id, abcde: 'A', estimateMin: 25, sample: true, status: 'done', completedAt: new Date() },
    { title: 'Viết hàm thu hồi license và chặn đăng nhập', parent: offboard._id, goal: gM365._id, abcde: 'A', estimateMin: 50, sample: true },
  ]);

  // a few time logs over the last days so reports are not empty
  const logs = [];
  const mk = (daysAgo, h, mins, task, kind = 'free', extra = {}) => {
    const s = new Date(); s.setDate(s.getDate() - daysAgo); s.setHours(h, 0, 0, 0);
    logs.push({ task: task._id, start: s, end: new Date(s.getTime() + mins * 60000), kind, ...extra });
  };
  mk(1, 8, 25, tasks[12], 'pomodoro', { pomodoroCompleted: true });
  mk(1, 9, 50, tasks[3]);
  mk(1, 14, 25, tasks[1], 'pomodoro', { pomodoroCompleted: true, interruptions: 1 });
  mk(2, 8, 60, tasks[13], 'focus');
  mk(2, 10, 30, tasks[9]);
  mk(2, 15, 45, tasks[7]);
  await TimeLog.insertMany(logs);
  return sampleCounts();
}

export async function deleteSample() {
  const sampleTaskIds = await Task.find({ sample: true }).distinct('_id');
  const childIds = await Task.find({ parent: { $in: sampleTaskIds } }).distinct('_id');
  const ids = [...sampleTaskIds, ...childIds];
  const sampleGoalIds = await Goal.find({ sample: true }).distinct('_id');
  const [t, , , g, unlinked] = await Promise.all([
    Task.deleteMany({ _id: { $in: ids } }),
    TimeLog.deleteMany({ task: { $in: ids } }),
    AgentRun.deleteMany({ task: { $in: ids } }),
    Goal.deleteMany({ _id: { $in: sampleGoalIds } }),
    Task.updateMany({ goal: { $in: sampleGoalIds }, _id: { $nin: ids } }, { $set: { goal: null } }),
  ]);
  return { tasks: t.deletedCount, goals: g.deletedCount, unlinkedTasks: unlinked.modifiedCount };
}
