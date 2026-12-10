import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FrogCore

struct SettingsView: View {
    @Environment(L10n.self) private var l
    @Environment(AppStore.self) private var store
    @State private var message: String?
    @State private var isError = false
    @State private var pendingImport: (url: URL, data: Data)?

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(page: .settings)
                GroupBox(l.t("common.language")) {
                    Picker(l.t("common.language"), selection: $store.settings.language) {
                        Text("Tiếng Việt").tag("vi")
                        Text("English").tag("en")
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                }
                dataBox
            }
            .padding(24)
        }
        .alert(l.t("settings.import"), isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } })) {
            Button(l.t("common.cancel"), role: .cancel) { pendingImport = nil }
            Button(l.t("common.confirm"), role: .destructive) { doImport() }
        } message: {
            Text(l.t("settings.importConfirm"))
        }
    }

    private var dataBox: some View {
        let c = store.counts
        return GroupBox(l.t("settings.data")) {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(c.tasks) tasks · \(c.goals) goals · \(c.timelogs) time logs · \(c.runs) AI runs · \(c.ideas) ideas")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button(l.t("settings.export")) { doExport() }
                    Button(l.t("settings.import")) { pickImport() }
                    Button("Finder") { NSWorkspace.shared.activateFileViewerSelecting([AppStore.supportDir]) }
                }
                if let message {
                    Text(message).foregroundStyle(isError ? .red : .green).textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }

    private func doExport() {
        do {
            let data = try store.exportBackup()
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "frogfirst-backup-\(Day.ymd()).json"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
            show(l.t("common.saved") + ": " + url.path, error: false)
        } catch { show(error.localizedDescription, error: true) }
    }

    private func pickImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            _ = try Backup.parse(data) // validate before asking
            pendingImport = (url, data)
        } catch { show(error.localizedDescription, error: true) }
    }

    private func doImport() {
        guard let p = pendingImport else { return }
        pendingImport = nil
        do {
            let r = try store.restore(p.data)
            show(l.t("settings.importDone", ["goals": r.goals, "tasks": r.tasks, "timelogs": r.timelogs, "runs": r.runs,
                                             "skipped": r.skipped]), error: false)
        } catch { show(error.localizedDescription, error: true) }
    }

    private func show(_ s: String, error: Bool) { message = s; isError = error }
}
