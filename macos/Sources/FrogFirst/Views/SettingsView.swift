import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FrogCore

struct SettingsView: View {
    @Environment(L10n.self) private var l
    @Environment(AppStore.self) private var store
    @Environment(PomodoroController.self) private var pomo
    @Environment(AutoBackupController.self) private var backups
    @State private var message: String?
    @State private var isError = false
    @State private var pendingImport: (url: URL, data: Data)?
    @State private var confirmSampleDelete = false
    @State private var newKra = ""
    @State private var loginItem = LoginItem.enabled

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(page: .settings)
                GroupBox(l.t("settings.general")) {
                    Form {
                        Picker(l.t("common.language"), selection: $store.settings.language) {
                            Text("Tiếng Việt").tag("vi")
                            Text("English").tag("en")
                        }
                        .pickerStyle(.segmented).frame(maxWidth: 380)
                        Stepper("\(l.t("settings.urgentDays")): \(store.settings.urgentDays)", value: $store.settings.urgentDays, in: 0...30)
                        Stepper("\(l.t("settings.focusMinutes")): \(store.settings.focusMinutes)", value: $store.settings.focusMinutes, in: 5...240, step: 5)
                        LabeledContent(l.t("settings.workdayStart")) {
                            HMField(value: Binding(get: { store.settings.workdayStart }, set: { if let v = $0 { store.settings.workdayStart = v } }))
                        }
                        LabeledContent(l.t("settings.keyAreas")) {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(store.settings.keyAreas, id: \.self) { k in
                                    HStack {
                                        Text(k)
                                        Button { store.settings.keyAreas.removeAll { $0 == k } } label: { Image(systemName: "minus.circle") }
                                            .buttonStyle(.borderless)
                                    }
                                }
                                TextField("+ KRA", text: $newKra).frame(width: 200).onSubmit {
                                    let k = newKra.trimmingCharacters(in: .whitespaces)
                                    if !k.isEmpty && !store.settings.keyAreas.contains(k) { store.settings.keyAreas.append(k) }
                                    newKra = ""
                                }
                            }
                        }
                    }
                    .padding(6)
                }
                GroupBox(l.t("settings.claude")) {
                    Form {
                        Toggle(l.t("claude.auto"), isOn: $store.settings.aiPlanAuto)
                        LabeledContent(l.t("claude.autoTime")) {
                            HMField(value: Binding(get: { store.settings.aiPlanTime }, set: { if let v = $0 { store.settings.aiPlanTime = v } }))
                        }
                        Picker(l.t("settings.autoAgent"), selection: $store.settings.aiAutoAgent) {
                            ForEach(AgentId.allCases.filter(\.isCLI), id: \.rawValue) { agent in
                                Text(agent.displayName).tag(agent.rawValue)
                            }
                        }
                        TextField(l.t("claude.model"), text: $store.settings.aiPlanModel, prompt: Text(l.t("claude.modelPh")))
                        TextField(l.t("devin.model"), text: $store.settings.devinModel, prompt: Text(DevinModels.defaultModel))
                        DevinModelStatus()
                        Stepper("\(l.t("settings.capacity")): \(Fmt.minutes(store.settings.aiPlanCapacityMin))",
                                value: $store.settings.aiPlanCapacityMin, in: 30...960, step: 30)
                        CLICheck()
                    }
                    .padding(6)
                }
                GroupBox(l.t("settings.evening")) {
                    Form {
                        Toggle(l.t("evening.enabled"), isOn: $store.settings.eveningReminder)
                        LabeledContent(l.t("evening.time")) {
                            HMField(value: Binding(get: { store.settings.eveningReminderTime },
                                                   set: { if let v = $0 { store.settings.eveningReminderTime = v } }))
                        }
                    }
                    .padding(6)
                }
                GroupBox(l.t("settings.pomodoro")) {
                    Form {
                        Stepper("\(l.t("settings.pomoWork")): \(store.settings.pomodoroWork)", value: $store.settings.pomodoroWork, in: 1...120)
                        Stepper("\(l.t("settings.pomoShort")): \(store.settings.pomodoroShortBreak)", value: $store.settings.pomodoroShortBreak, in: 1...60)
                        Stepper("\(l.t("settings.pomoLong")): \(store.settings.pomodoroLongBreak)", value: $store.settings.pomodoroLongBreak, in: 1...90)
                        Stepper("\(l.t("settings.pomoEvery")): \(store.settings.pomodoroLongEvery)", value: $store.settings.pomodoroLongEvery, in: 2...12)
                        Toggle(l.t("settings.pomoAuto"), isOn: $store.settings.pomodoroAutoBreak)
                        Toggle(l.t("settings.pomoSound"), isOn: $store.settings.pomodoroSound)
                        Toggle(l.t("settings.launchAtLogin"), isOn: Binding(get: { loginItem }, set: { LoginItem.set($0); loginItem = LoginItem.enabled }))
                        Button(l.t("settings.notifications")) { pomo.requestNotificationPermission() }
                    }
                    .padding(6)
                }
                dataBox
            }
            .padding(24)
        }
        .confirmationDialog(l.t("settings.sampleDeleteConfirm", ["tasks": store.sampleCounts.tasks, "goals": store.sampleCounts.goals]),
                            isPresented: $confirmSampleDelete) {
            Button(l.t("common.delete"), role: .destructive) {
                let r = store.deleteSample()
                show(l.t("settings.sampleDeleted", ["tasks": r.tasks, "goals": r.goals]), error: false)
            }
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
                Divider()
                autoBackupSection
                Divider()
                let sc = store.sampleCounts
                HStack {
                    Button(l.t("settings.sampleCreate")) { store.createSample(); show(l.t("settings.sampleCreated"), error: false) }
                    if sc.tasks + sc.goals > 0 {
                        Button(l.t("settings.sampleDelete", ["tasks": sc.tasks, "goals": sc.goals]), role: .destructive) { confirmSampleDelete = true }
                    }
                }
                if let message {
                    Text(message).foregroundStyle(isError ? .red : .green).textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }

    private var autoBackupSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(l.t("settings.autoBackup", ["keep": AutoBackup.defaultKeep])).font(.callout.weight(.medium))
            if let at = backups.lastBackupAt {
                Text(l.t("settings.autoBackupLast", ["at": at.formatted(date: .abbreviated, time: .shortened)]))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text(l.t("settings.autoBackupNone")).font(.callout).foregroundStyle(.secondary)
            }
            if let err = backups.lastError {
                Text(l.t("settings.autoBackupError", ["error": err])).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }
            HStack(spacing: 6) {
                Text(l.t("settings.backupFolder")).font(.callout)
                Text(store.settings.backupFolder).font(.callout.monospaced()).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            }
            HStack {
                Button(l.t("settings.autoBackupNow")) { backups.runNow() }
                Button(l.t("settings.autoBackupOpen")) {
                    let dir = backups.folder
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(dir)
                }
                Button(l.t("settings.backupChange")) { chooseBackupFolder() }
            }
        }
    }

    private func doExport() {
        do {
            let data = try store.exportBackup()
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "frogfirst-backup-\(Day.ymd()).json"
            try? FileManager.default.createDirectory(at: backups.folder, withIntermediateDirectories: true)
            panel.directoryURL = backups.folder
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
            show(l.t("common.saved") + ": " + url.path, error: false)
        } catch { show(error.localizedDescription, error: true) }
    }

    private func chooseBackupFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = backups.folder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = url.path.hasPrefix(home + "/") ? "~" + String(url.path.dropFirst(home.count)) : url.path
        backups.changeFolder(to: path)
        show(l.t("settings.backupMoved", ["path": path]), error: false)
    }

    private func pickImport() {
        let panel = NSOpenPanel()
        panel.directoryURL = backups.folder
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
