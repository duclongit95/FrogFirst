import SwiftUI
import SwiftData
import Charts
import FrogCore

struct ReportsView: View {
    @Environment(AppStore.self) private var store
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]
    @Query private var logs: [TimeLogItem]
    @Query(sort: \ProjectItem.createdAt) private var projects: [ProjectItem]
    @State private var weekStart = Day.weekStart(Day.ymd())

    var body: some View {
        let board = Board(tasks: tasks, goals: goals, settings: store.settings)
        let r = Reports.week(start: weekStart, logs: logs.map(\.rlog), tasks: tasks.map { rtask($0, board) })
        let days = l.list("reports.days")
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom) {
                    PageHeader(page: .reports)
                    Spacer()
                    Button { weekStart = Day.addDays(weekStart, -7) } label: { Image(systemName: "chevron.left") }
                    Text(l.t("reports.week", ["start": Fmt.ymdShort(r.weekStart), "end": Fmt.ymdShort(r.weekEnd)])).monospacedDigit()
                    Button { weekStart = Day.addDays(weekStart, 7) } label: { Image(systemName: "chevron.right") }
                    Button(l.t("common.today")) { weekStart = Day.weekStart(Day.ymd()) }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                    KPI(label: l.t("reports.minutes"), value: Fmt.minutes(r.totalMinutes))
                    KPI(label: l.t("reports.frogs"), value: "🐸 \(r.frogsEaten)/\(r.frogsSet)", tint: Theme.frog)
                    KPI(label: l.t("reports.tomatoes"), value: "🍅 \(r.pomodoros) / ⚡ \(r.interruptions)")
                    KPI(label: l.t("reports.topPct"), value: r.totalMinutes == 0 ? "—" : "\(r.topPct)%", tint: Theme.orange)
                    KPI(label: l.t("reports.done"), value: "\(r.doneCount)")
                    KPI(label: l.t("reports.accuracy"), value: r.estimateAccuracy.map { "\($0)%" } ?? "—",
                        sub: r.estimateSamples > 0 ? "n = \(r.estimateSamples)" : nil)
                }
                Card {
                    SectionTitle(text: l.t("reports.daily"))
                    Chart {
                        ForEach(Array(r.daily.enumerated()), id: \.offset) { i, d in
                            let label = i < days.count ? days[i] : d.date
                            BarMark(x: .value("day", label), y: .value("min", d.top20))
                                .foregroundStyle(by: .value("kind", l.t("reports.top20")))
                            BarMark(x: .value("day", label), y: .value("min", d.other))
                                .foregroundStyle(by: .value("kind", l.t("reports.other")))
                        }
                    }
                    .chartForegroundStyleScale([l.t("reports.top20"): Theme.orange, l.t("reports.other"): Color.gray.opacity(0.5)])
                    .frame(height: 240)
                }
                Card {
                    SectionTitle(text: l.t("reports.byProject"))
                    distribution(byProject())
                }
                HStack(alignment: .top, spacing: 12) {
                    Card {
                        SectionTitle(text: l.t("reports.byAbcde"))
                        distribution(["A", "B", "C", "D", "E", "none"].map { k in
                            (k == "none" ? l.t("abcde.none") : k, r.byAbcde[k] ?? 0, Theme.abcde(Abcde(rawValue: k)))
                        })
                    }
                    Card {
                        SectionTitle(text: l.t("reports.byQuadrant"))
                        distribution(["Q1", "Q2", "Q3", "Q4", "none"].map { k in
                            (k == "none" ? "—" : k, r.byQuadrant[k] ?? 0, Theme.quadrant(Quadrant(rawValue: k)))
                        })
                    }
                }
            }
            .padding(24)
        }
    }

    /// Minutes per project this week (sub-task time counts for the project of the task).
    private func byProject() -> [(String, Int, Color)] {
        let end = Day.addDays(weekStart, 7)
        let taskProject = Dictionary(tasks.map { ($0.uid, $0.projectId) }, uniquingKeysWith: { a, _ in a })
        var mins: [String: Double] = [:]
        for log in logs {
            let d = Day.ymd(log.start)
            guard d >= weekStart && d < end else { continue }
            let pid = log.taskId.flatMap { taskProject[$0] ?? nil } ?? ""
            mins[pid, default: 0] += Reports.logMinutes(start: log.start, end: log.end)
        }
        return mins.map { k, v in
            let p = projects.first { $0.uid == k }
            return (p.map { $0.icon + " " + $0.name } ?? l.t("proj.none"), Int(v.rounded()), p.map { Color(hex: $0.color) } ?? .gray)
        }
        .sorted { $0.1 > $1.1 }
    }

    @ViewBuilder private func distribution(_ rows: [(String, Int, Color)]) -> some View {
        let total = max(1, rows.reduce(0) { $0 + $1.1 })
        if rows.allSatisfy({ $0.1 == 0 }) { EmptyHint(text: l.t("reports.noData")) } else {
            ForEach(rows.filter { $0.1 > 0 }, id: \.0) { row in
                HStack {
                    Text(row.0).lineLimit(1).frame(width: rows.count > 0 && rows.contains { $0.0.count > 6 } ? 200 : 60, alignment: .leading).font(.callout.bold()).foregroundStyle(row.2)
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 4).fill(row.2.opacity(0.8))
                            .frame(width: max(4, geo.size.width * CGFloat(row.1) / CGFloat(total)))
                    }
                    .frame(height: 14)
                    Text(Fmt.minutes(row.1)).font(.caption.monospacedDigit()).frame(width: 60, alignment: .trailing)
                }
            }
        }
    }
}
