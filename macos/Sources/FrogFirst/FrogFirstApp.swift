import SwiftUI
import AppKit
import SwiftData

@main
struct FrogFirstApp: App {
    @State private var store: AppStore
    @State private var pomo: PomodoroController
    @State private var ai: AIRunner
    @State private var planner: PlanController
    @State private var ideas: IdeasController
    @State private var brain: ProjectBrain
    @State private var backups: AutoBackupController
    @State private var l10n = L10n()
    @State private var ui = UIState()

    init() {
        let store = AppStore()
        _store = State(initialValue: store)
        _pomo = State(initialValue: PomodoroController(store: store))
        let ai = AIRunner(store: store)
        _ai = State(initialValue: ai)
        _planner = State(initialValue: PlanController(store: store, ai: ai))
        _ideas = State(initialValue: IdeasController(store: store, ai: ai))
        _brain = State(initialValue: ProjectBrain(store: store, ai: ai))
        _backups = State(initialValue: AutoBackupController(store: store))
        // Needed when launched as a bare SwiftPM executable (`swift run`); harmless inside the .app bundle.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("FrogFirst", id: "main") {
            ContentView()
                .environment(store)
                .environment(l10n)
                .environment(ui)
                .environment(pomo)
                .environment(ai)
                .environment(planner)
                .environment(ideas)
                .environment(brain)
                .environment(backups)
                .modelContainer(store.container)
                .onAppear { l10n.language = store.settings.language }
                .onChange(of: store.settings.language) { _, v in l10n.language = v }
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandMenu("Pomodoro") {
                Button(l10n.t("pomo.start")) { pomo.start(task: nil) }.disabled(pomo.isActive)
                Button(l10n.t("pomo.pause")) { pomo.pause() }.disabled(!pomo.state.running)
                Button(l10n.t("pomo.resume")) { pomo.resume() }.disabled(!pomo.isActive || pomo.state.running)
                Button(l10n.t("pomo.stop")) { pomo.stop() }.disabled(!pomo.isActive)
            }
            CommandGroup(replacing: .newItem) {
                Button(l10n.t("keys.newTask")) { ui.newTask = NewTaskRequest() }.keyboardShortcut("n")
            }
        }

        Window("FrogFirst – Capture", id: "capture") {
            CaptureView()
                .environment(store)
                .environment(l10n)
                .environment(brain)
                .modelContainer(store.container)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        MenuBarExtra {
            MenuBarContent()
                .environment(store)
                .environment(l10n)
                .environment(pomo)
        } label: {
            Text(pomo.menuTitle).monospacedDigit()
        }
    }
}
