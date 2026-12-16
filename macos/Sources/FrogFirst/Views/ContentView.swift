import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(L10n.self) private var l
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]
    @State private var shortcuts = Shortcuts()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var ui = ui
        ZStack {
            NavigationSplitView {
                Sidebar(page: $ui.page)
                    .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
            } detail: {
                HStack(spacing: 0) {
                    detail
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .safeAreaInset(edge: .top, spacing: 0) { EveningBanner() }
                        .safeAreaInset(edge: .bottom, spacing: 0) { TimerBar() }
                    // Task drawer as a plain side panel (SwiftUI's .inspector mis-placed hit areas under the toolbar)
                    if let id = ui.inspected, let t = tasks.first(where: { $0.uid == id }) {
                        Divider()
                        TaskInspector(task: t, board: Board(tasks: tasks, goals: goals, settings: store.settings))
                            .id(id)
                            .frame(width: 400)
                            .background(.background)
                            .transition(.move(edge: .trailing))
                    }
                }
                .animation(.easeInOut(duration: 0.18), value: ui.inspected)
            }
            if let id = ui.frogMode {
                FrogModeView(taskId: id).transition(.opacity).zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: ui.frogMode)
        .sheet(item: $ui.sheet) { sheet in
            switch sheet {
            case .newTask(let req): NewTaskSheet(request: req)
            case .shortcuts: ShortcutHelp()
            case .delegate(let id):
                if let t = tasks.first(where: { $0.uid == id }) { DelegateSheet(task: t) } else { MissingSheet() }
            case .assist(let req):
                if let t = tasks.first(where: { $0.uid == req.taskId }) { AssistSheet(task: t, agent: req.agent) } else { MissingSheet() }
            case .run(let id): RunViewer(runId: id)
            }
        }
        .onAppear {
            shortcuts.install(ui: ui, store: store)
            GlobalHotKey.shared.action = { openWindow(id: "capture"); NSApp.activate(ignoringOtherApps: true) }
            GlobalHotKey.shared.register()
        }
    }

    @ViewBuilder private var detail: some View {
        switch ui.page ?? .today {
        case .today: TodayView()
        case .tasks: TasksView()
        case .projects: ProjectsView()
        case .goals: GoalsView()
        case .matrix: MatrixView()
        case .pareto: ParetoView()
        case .planning: PlanningView()
        case .reports: ReportsView()
        case .pomodoro: PomodoroView()
        case .ai: AiHubView()
        case .ideas: IdeasView()
        case .week: WeekView()
        case .settings: SettingsView()
        case let p: PlaceholderPage(page: p)
        }
    }
}

struct Sidebar: View {
    @Environment(L10n.self) private var l
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Binding var page: Page?

    var body: some View {
        VStack(spacing: 0) {
            LogoHeader()
                .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 10)
            List(selection: $page) {
                ForEach(Page.allCases) { p in
                    HStack {
                        Label(l.t("nav.\(p.rawValue)"), systemImage: p.icon)
                        Spacer()
                        Text(String(p.key)).font(.caption.monospaced()).foregroundStyle(.tertiary)
                    }
                    .tag(p)
                }
            }
            .listStyle(.sidebar)
            Button { ui.newTask = NewTaskRequest() } label: {
                Text(l.t("common.newTask")).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(Theme.frog)
            .padding(.horizontal, 12).padding(.top, 8)
            HStack {
                Button(store.settings.language == "vi" ? "EN" : "VI") {
                    store.settings.language = store.settings.language == "vi" ? "en" : "vi"
                }
                .help(l.t("common.language"))
                Spacer()
                Button("?") { ui.showShortcuts = true }.help(l.t("keys.title"))
            }
            .padding(12)
        }
    }
}

struct LogoHeader: View {
    @Environment(L10n.self) private var l
    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Theme.navy)
                Text("🐸").font(.system(size: 18))
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 0) {
                (Text("Frog").foregroundColor(Theme.frog) + Text("First").foregroundColor(Theme.orange))
                    .font(.system(size: 17, weight: .bold))
                Text(l.t("app.tagline")).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

struct PageHeader: View {
    @Environment(L10n.self) private var l
    let page: Page
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(l.t("nav.\(page.rawValue)")).font(.largeTitle.bold())
            Text(l.t("pageDesc.\(page.rawValue)")).foregroundStyle(.secondary)
        }
    }
}

struct PlaceholderPage: View {
    @Environment(L10n.self) private var l
    let page: Page
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(page: page)
            Text(l.t("common.comingSoon", ["phase": page.phase]))
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(24)
    }
}

/// Shown if a sheet's task disappeared; closes itself.
struct MissingSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { Text("—").padding(40).onAppear { dismiss() } }
}
