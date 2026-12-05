import { Routes, Route, Navigate } from 'react-router-dom';
import Sidebar from './components/Sidebar.jsx';
import TaskDrawer from './components/TaskDrawer.jsx';
import FrogMode from './components/FrogMode.jsx';
import TimerBar from './components/TimerBar.jsx';
import { ConfirmDialog, Toasts } from './components/Dialogs.jsx';
import TodayPage from './pages/TodayPage.jsx';
import TasksPage from './pages/TasksPage.jsx';
import GoalsPage from './pages/GoalsPage.jsx';
import MatrixPage from './pages/MatrixPage.jsx';
import ParetoPage from './pages/ParetoPage.jsx';
import PlanningPage from './pages/PlanningPage.jsx';
import ReportsPage from './pages/ReportsPage.jsx';
import SettingsPage from './pages/SettingsPage.jsx';
import PomodoroPage from './pages/PomodoroPage.jsx';
import AiHubPage from './pages/AiHubPage.jsx';
import WeekPage from './pages/WeekPage.jsx';
import IdeasPage from './pages/IdeasPage.jsx';
import DelegateDialog from './components/DelegateDialog.jsx';
import RunViewer from './components/RunViewer.jsx';
import AssistModal from './components/AssistModal.jsx';
import { useUI } from './lib/ui.jsx';
import { useShortcuts } from './lib/shortcuts.jsx';
import EveningReminder from './components/EveningReminder.jsx';
import ShortcutHelp from './components/ShortcutHelp.jsx';

export default function App() {
  const { newTask } = useUI();
  const { help, closeHelp } = useShortcuts();
  return (
    <div className="layout">
      <Sidebar onNewTask={() => newTask()} />
      <main className="main">
        <EveningReminder />
        <Routes>
          <Route path="/" element={<TodayPage />} />
          <Route path="/tasks" element={<TasksPage />} />
          <Route path="/goals" element={<GoalsPage />} />
          <Route path="/matrix" element={<MatrixPage />} />
          <Route path="/pareto" element={<ParetoPage />} />
          <Route path="/planning" element={<PlanningPage />} />
          <Route path="/reports" element={<ReportsPage />} />
          <Route path="/settings" element={<SettingsPage />} />
          <Route path="/week" element={<WeekPage />} />
          <Route path="/pomodoro" element={<PomodoroPage />} />
          <Route path="/ideas" element={<IdeasPage />} />
          <Route path="/ai" element={<AiHubPage />} />
          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
      </main>
      <TimerBar />
      <TaskDrawer />
      <FrogMode />
      <DelegateDialog />
      <RunViewer />
      <AssistModal />
      <ConfirmDialog />
      {help && <ShortcutHelp onClose={closeHelp} />}
      <Toasts />
    </div>
  );
}
