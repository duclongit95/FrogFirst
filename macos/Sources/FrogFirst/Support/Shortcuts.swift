import AppKit
import FrogCore

/// Single-key shortcuts (t, k, w, m, 8, g, i, p, l, a, r, s, n, f, ?) — ignored while typing or when a sheet/alert is open.
@MainActor
final class Shortcuts {
    private var monitor: Any?

    func install(ui: UIState, store: AppStore) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection([.command, .control, .option])
            guard mods.isEmpty, let window = event.window, window.attachedSheet == nil, window.isKeyWindow,
                  NSApp.modalWindow == nil, !(window.firstResponder is NSText),
                  ui.newTask == nil, ui.delegateTask == nil, ui.viewRun == nil, ui.assist == nil, !ui.showShortcuts,
                  let ch = event.charactersIgnoringModifiers?.lowercased(), ch.count == 1 else { return event }
            if ui.frogMode != nil { return event } // Frog Mode: only Esc (handled by its button)
            if ch == "?" || (ch == "/" && event.modifierFlags.contains(.shift)) { ui.showShortcuts = true; return nil }
            if ch == "n" { ui.newTask = NewTaskRequest(); return nil }
            if ch == "f" {
                let today = Day.ymd()
                if let frog = store.all(TaskItem.self).first(where: { $0.frogDate == today && $0.parentId == nil && $0.status.isOpen }) {
                    ui.frogMode = frog.uid
                }
                return nil
            }
            if let p = Page.allCases.first(where: { String($0.key) == ch }) { ui.page = p; return nil }
            return event
        }
    }
}
