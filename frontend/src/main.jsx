import React from 'react';
import { createRoot } from 'react-dom/client';
import { BrowserRouter } from 'react-router-dom';
import '@fontsource/be-vietnam-pro/vietnamese-400.css';
import '@fontsource/be-vietnam-pro/vietnamese-500.css';
import '@fontsource/be-vietnam-pro/vietnamese-600.css';
import '@fontsource/be-vietnam-pro/vietnamese-700.css';
import '@fontsource/be-vietnam-pro/vietnamese-800.css';
import '@fontsource/be-vietnam-pro/latin-400.css';
import '@fontsource/be-vietnam-pro/latin-500.css';
import '@fontsource/be-vietnam-pro/latin-600.css';
import '@fontsource/be-vietnam-pro/latin-700.css';
import '@fontsource/be-vietnam-pro/latin-800.css';
import './styles/tokens.css';
import './styles/app.css';
import './styles/components.css';
import App from './App.jsx';
import { ThemeProvider } from './lib/theme.jsx';
import { SettingsProvider } from './lib/settings.jsx';
import { I18nProvider } from './i18n/index.jsx';
import { UIProvider } from './lib/ui.jsx';
import { TimerProvider } from './lib/timer.jsx';
import { PomodoroProvider } from './lib/pomodoro.jsx';

createRoot(document.getElementById('root')).render(
  <React.StrictMode>
    <BrowserRouter>
      <ThemeProvider>
        <SettingsProvider>
          <I18nProvider>
            <UIProvider>
              <TimerProvider>
                <PomodoroProvider>
                  <App />
                </PomodoroProvider>
              </TimerProvider>
            </UIProvider>
          </I18nProvider>
        </SettingsProvider>
      </ThemeProvider>
    </BrowserRouter>
  </React.StrictMode>,
);

// PWA: register the service worker in production builds only
if ('serviceWorker' in navigator && import.meta.env.PROD) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/sw.js').catch((err) => console.warn('[sw] registration failed', err));
  });
}
