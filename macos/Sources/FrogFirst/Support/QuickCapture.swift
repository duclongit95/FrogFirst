import SwiftUI
import SwiftData
import Carbon.HIToolbox

/// Global ⌥⌘J hot key (Carbon, no Accessibility permission needed) that opens the quick-capture window.
final class GlobalHotKey {
    nonisolated(unsafe) static let shared = GlobalHotKey()
    var action: (() -> Void)?
    private var ref: EventHotKeyRef?

    func register() {
        guard ref == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { GlobalHotKey.shared.action?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x4652_4F47), id: 1) // "FROG"
        RegisterEventHotKey(UInt32(kVK_ANSI_J), UInt32(cmdKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
    }
}

struct CaptureView: View {
    @Environment(ProjectBrain.self) private var brain
    @Environment(L10n.self) private var l
    @Environment(\.dismissWindow) private var dismissWindow
    @Query(sort: \ProjectItem.lastActivityAt, order: .reverse) private var projects: [ProjectItem]
    @State private var text = ""
    @State private var projectId: String?
    @FocusState private var focused: Bool

    var body: some View {
        let active = projects.filter { $0.status == "active" || $0.status == "paused" }
        VStack(alignment: .leading, spacing: 10) {
            Text(l.t("capture.title")).font(.headline)
            if active.isEmpty { Text(l.t("capture.noProject")).foregroundStyle(.secondary) } else {
                Picker(l.t("proj.project"), selection: $projectId) {
                    ForEach(active) { Text($0.icon + " " + $0.name).tag(String?.some($0.uid)) }
                }
                TextField(l.t("capture.ph"), text: $text, axis: .vertical).lineLimit(3...6).textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(save)
                HStack {
                    Spacer()
                    Button(l.t("common.cancel")) { dismissWindow(id: "capture") }.keyboardShortcut(.cancelAction)
                    Button(l.t("capture.save"), action: save).keyboardShortcut(.defaultAction)
                        .disabled(projectId == nil || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(16)
        .frame(width: 440)
        .onAppear { projectId = projectId ?? active.first?.uid; focused = true }
    }

    private func save() {
        guard let id = projectId else { return }
        brain.capture(text, projectId: id)
        text = ""
        dismissWindow(id: "capture")
    }
}
