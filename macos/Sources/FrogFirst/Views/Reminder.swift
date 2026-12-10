import SwiftUI
import SwiftData
import UserNotifications
import FrogCore

/// Evening reminder: after eveningReminderTime, if tomorrow has no tasks or no frog → banner + one notification a day.
struct EveningBanner: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    @AppStorage("eveningDismissed") private var dismissed = ""
    @AppStorage("eveningNotified") private var notified = ""

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let reason = EveningBanner.reason(tasks: tasks, settings: store.settings, now: ctx.date)
            let today = Day.ymd(ctx.date)
            if let reason, dismissed != today {
                HStack(spacing: 12) {
                    Text("🌙").font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.t("evening.title")).bold()
                        Text(l.t(reason)).font(.callout)
                    }
                    Spacer()
                    Button(l.t("evening.plan")) { ui.page = .planning; dismissed = today }.buttonStyle(.borderedProminent).tint(Theme.orange)
                    Button(l.t("evening.later")) { dismissed = today }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Theme.orange.opacity(0.15))
                .overlay(alignment: .bottom) { Divider() }
                .onAppear { notify(reason, today) }
            }
        }
    }

    static func reason(tasks: [TaskItem], settings: BSettings, now: Date) -> String? {
        guard settings.eveningReminder, let at = HM.toMin(settings.eveningReminderTime), HM.minutesOfDay(now) >= at else { return nil }
        let tomorrow = Day.addDays(Day.ymd(now), 1)
        let planned = tasks.filter { $0.parentId == nil && $0.status.isOpen && ($0.plannedDate == tomorrow || $0.frogDate == tomorrow) }
        if planned.isEmpty { return "evening.noTasks" }
        if !planned.contains(where: { $0.frogDate == tomorrow }) { return "evening.noFrog" }
        return nil
    }

    private func notify(_ reason: String, _ today: String) {
        guard notified != today else { return }
        notified = today
        let c = UNMutableNotificationContent()
        c.title = l.t("evening.title"); c.body = l.t(reason)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "frogfirst.evening", content: c, trigger: nil))
    }
}

/// "?" help sheet listing the single-key shortcuts.
struct ShortcutHelp: View {
    @Environment(L10n.self) private var l
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(l.t("keys.title")).font(.title2.bold())
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row("n", l.t("keys.newTask"))
                row("f", l.t("keys.frog"))
                ForEach(Page.allCases) { p in row(String(p.key), l.t("nav.\(p.rawValue)")) }
                row("?", l.t("keys.help"))
                row("Esc", l.t("keys.esc"))
            }
            Text(l.t("keys.note")).font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button(l.t("common.close")) { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(22).frame(width: 420)
    }
    private func row(_ k: String, _ label: String) -> some View {
        GridRow {
            Text(k).font(.body.monospaced().bold()).padding(.horizontal, 8).padding(.vertical, 2)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
            Text(label)
        }
    }
}
