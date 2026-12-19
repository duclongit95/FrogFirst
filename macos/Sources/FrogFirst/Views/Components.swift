import SwiftUI
import FrogCore

struct Card<Content: View>: View {
    var accent: Color? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(accent ?? Color.primary.opacity(0.08), lineWidth: accent == nil ? 1 : 1.5))
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View { Text(text).font(.headline) }
}

struct KPI: View {
    let label: String
    let value: String
    var sub: String? = nil
    var tint: Color = .primary
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold()).foregroundStyle(tint).monospacedDigit()
            if let sub { Text(sub).font(.caption2).foregroundStyle(.secondary) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
    }
}

struct AbcdeBadge: View {
    let abcde: Abcde?
    var rank: Int? = nil
    var body: some View {
        Text((abcde?.rawValue ?? "·") + (rank.map { "\($0)" } ?? ""))
            .font(.caption.bold().monospaced())
            .frame(minWidth: 22, minHeight: 20)
            .padding(.horizontal, 3)
            .foregroundStyle(.white)
            .background(Theme.abcde(abcde).opacity(abcde == nil ? 0.35 : 1), in: RoundedRectangle(cornerRadius: 5))
    }
}

struct Chip: View {
    let text: String
    var color: Color = .secondary
    var body: some View {
        Text(text).font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: Capsule())
    }
}

struct GoalDot: View {
    let goal: GoalItem?
    var body: some View {
        if let goal {
            HStack(spacing: 4) {
                Circle().fill(Color(hex: goal.color)).frame(width: 7, height: 7)
                Text(goal.title).lineLimit(1)
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// One task line: done checkbox, ABCDE, ★ top 20%, 🐸, title, goal, due, estimate, quadrant.
struct TaskRow: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let task: TaskItem
    let board: Board
    var showQuadrant = true
    var compact = false

    var body: some View {
        let a = board.a(task)
        HStack(spacing: 8) {
            Button { store.setDone(task, task.status != .done) } label: {
                Image(systemName: task.status == .done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.status == .done ? Theme.frog : .secondary)
                    .font(.title3)
            }
            .buttonStyle(.plain)
            .help(task.status == .done ? l.t("task.reopen") : l.t("task.markDone"))
            AbcdeBadge(abcde: task.abcde, rank: task.abcdeRank)
            if a?.top20 == true { Text("★").foregroundStyle(Theme.orange).help(l.t("task.top20")) }
            if task.frogDate == board.today { Text("🐸") }
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .strikethrough(task.status == .done)
                    .foregroundStyle(task.status == .done ? .secondary : .primary)
                    .lineLimit(compact ? 1 : 2)
                if !compact {
                    HStack(spacing: 8) {
                        GoalDot(goal: board.goal(task))
                        if let due = task.dueDate { DueLabel(due: due, urgent: a?.urgent == true) }
                        if task.status == .ai_running || task.status == .review { Chip(text: l.t("status.\(task.statusRaw)"), color: Theme.aiPurple) }
                        let subs = board.children(of: task)
                        if !subs.isEmpty { Text("☰ \(subs.filter { $0.status == .done }.count)/\(subs.count)").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            Spacer(minLength: 4)
            if task.pomodoros > 0 { Text("🍅\(task.pomodoros)").font(.caption).foregroundStyle(.secondary) }
            if let est = task.estimateMin, est > 0 { Text(Fmt.minutes(est)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            if showQuadrant, let q = a?.effectiveQuadrant { Chip(text: q.rawValue, color: Theme.quadrant(q)) }
        }
        .padding(.vertical, compact ? 3 : 6)
        .padding(.horizontal, 8)
        .contentShape(Rectangle())
        .background(ui.inspected == task.uid ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .onTapGesture { ui.open(task) }
        .contextMenu { TaskMenu(task: task, board: board) }
    }
}

struct TaskMenu: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let task: TaskItem
    let board: Board
    var body: some View {
        Button(task.status == .done ? l.t("task.reopen") : l.t("task.markDone")) { store.setDone(task, task.status != .done) }
        if task.frogDate == board.today {
            Button(l.t("task.unsetFrog")) { store.unsetFrog(task) }
        } else {
            Button("🐸 " + l.t("task.setFrog")) { store.setFrog(task, date: board.today) }
        }
        Button(l.t("task.frogMode")) { ui.frogMode = task.uid }
        Button(l.t("task.startTimer")) { store.startTimer(task: task) }
        Menu("ABCDE") {
            ForEach(Abcde.allCases, id: \.self) { a in Button(l.t("abcde.\(a.rawValue)")) { task.abcde = a; store.touch(task) } }
        }
        Divider()
        Button(l.t("task.archive")) { store.archive(task) }
        Button(l.t("common.delete"), role: .destructive) { store.deleteTask(task) }
    }
}

struct DueLabel: View {
    @Environment(L10n.self) private var l
    let due: Date
    let urgent: Bool
    var body: some View {
        let overdue = due < Date()
        Label(Fmt.shortDate(due), systemImage: "calendar")
            .font(.caption)
            .foregroundStyle(overdue ? .red : (urgent ? .orange : .secondary))
            .help(overdue ? l.t("task.overdue") : l.t("task.dueDate"))
    }
}

struct QuoteView: View {
    @Environment(L10n.self) private var l
    var body: some View {
        let quotes = l.list("quotes")
        let q = quotes.isEmpty ? "" : quotes[Calendar.current.ordinality(of: .day, in: .year, for: Date())! % quotes.count]
        VStack(alignment: .leading, spacing: 4) {
            Text("“\(q)”").italic()
            Text(l.t("quoteAuthor")).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }
}

struct EmptyHint: View {
    let text: String
    var body: some View {
        Text(text).foregroundStyle(.secondary).font(.callout)
            .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 18)
    }
}

enum Fmt {
    static func minutes(_ m: Int) -> String {
        if m < 60 { return "\(m)′" }
        return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h\(String(format: "%02d", m % 60))"
    }
    static func shortDate(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "dd/MM"; return f.string(from: d)
    }
    static func ymdShort(_ s: String, language: String = "vi") -> String {
        guard let d = Day.parse(s) else { return s }
        return "\(Day.shortWeekday(s, language: language)) \(shortDate(d))"
    }
    static func dayMonth(_ s: String) -> String {
        guard let d = Day.parse(s) else { return s }
        return shortDate(d)
    }
    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }
}
