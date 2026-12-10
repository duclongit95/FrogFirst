import SwiftUI
import AppKit
import SwiftData

@main
struct FrogFirstApp: App {
    @State private var store = AppStore()
    @State private var l10n = L10n()
    @State private var ui = UIState()

    init() {
        // Needed when launched as a bare SwiftPM executable (`swift run`); harmless inside the .app bundle.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("FrogFirst", id: "main") {
            ContentView()
                .environment(store)
                .environment(l10n)
                .environment(ui)
                .modelContainer(store.container)
                .onAppear { l10n.language = store.settings.language }
                .onChange(of: store.settings.language) { _, v in l10n.language = v }
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(l10n.t("keys.newTask")) { ui.newTask = NewTaskRequest() }.keyboardShortcut("n")
            }
        }
    }
}
