import { Routes, Route, Navigate } from 'react-router-dom';
import Sidebar from './components/Sidebar.jsx';
import Placeholder from './components/Placeholder.jsx';
import TodayPage from './pages/TodayPage.jsx';

const PHASE = { tasks: 2, week: 6, matrix: 2, pareto: 2, goals: 2, pomodoro: 3, planning: 2, ai: 4, reports: 2, settings: 2 };

export default function App() {
  const openNewTask = () => { /* task drawer arrives in phase 2 */ };
  return (
    <div className="layout">
      <Sidebar onNewTask={openNewTask} />
      <main className="main">
        <Routes>
          <Route path="/" element={<TodayPage />} />
          {Object.entries(PHASE).map(([key, phase]) => (
            <Route key={key} path={`/${key}`} element={<Placeholder pageKey={key} phase={phase} />} />
          ))}
          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
      </main>
    </div>
  );
}
