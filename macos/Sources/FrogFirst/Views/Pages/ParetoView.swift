import SwiftUI
import SwiftData
import Charts
import FrogCore

struct ParetoView: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]
    @Query private var logs: [TimeLogItem]

    var body: some View {
        let board = Board(tasks: tasks, goals: goals, settings: store.settings)
        let curve = Priority.paretoCurve(board.annotatedList)
        let ws = Day.weekStart(board.today)
        let week = Reports.week(start: ws, logs: logs.map(\.rlog), tasks: tasks.map { rtask($0, board) })
        let maxValue = curve.map(\.value).max() ?? 1
        let byGoal = Reports.valueByGoal(board.annotatedList)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(page: .pareto)
                HStack(spacing: 12) {
                    KPI(label: l.t("pareto.topShare"), value: "\(Int(Priority.topValueShare(board.annotatedList).rounded()))%", tint: Theme.orange)
                    KPI(label: l.t("pareto.open"), value: "\(curve.count)", sub: "★ \(curve.filter(\.top).count)")
                    KPI(label: l.t("pareto.weekTime"), value: week.totalMinutes == 0 ? "—" : "\(week.topPct)%",
                        sub: Fmt.minutes(week.totalMinutes))
                }
                Card {
                    SectionTitle(text: l.t("pareto.chart"))
                    if curve.isEmpty {
                        EmptyHint(text: l.t("pareto.empty"))
                    } else {
                        Chart {
                            ForEach(Array(curve.enumerated()), id: \.element.id) { i, p in
                                BarMark(x: .value("#", i + 1), y: .value(l.t("pareto.value"), p.value))
                                    .foregroundStyle(p.top ? Theme.orange : Color.gray.opacity(0.5))
                            }
                            ForEach(Array(curve.enumerated()), id: \.element.id) { i, p in
                                LineMark(x: .value("#", i + 1), y: .value(l.t("pareto.cum"), p.cumPct / 100 * maxValue))
                                    .foregroundStyle(Theme.frog)
                                    .symbol(.circle)
                            }
                            RuleMark(y: .value("80%", 0.8 * maxValue))
                                .foregroundStyle(.red.opacity(0.7))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                .annotation(position: .top, alignment: .trailing) { Text("80%").font(.caption2).foregroundStyle(.red) }
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading)
                            AxisMarks(position: .trailing, values: [0, 0.25, 0.5, 0.75, 1].map { $0 * maxValue }) { v in
                                AxisGridLine()
                                AxisValueLabel { Text("\(Int(((v.as(Double.self) ?? 0) / maxValue * 100).rounded()))%") }
                            }
                        }
                        .frame(height: 280)
                        Text(l.t("pareto.explain")).font(.caption).foregroundStyle(.secondary)
                        ForEach(curve.filter(\.top)) { p in
                            if let t = board.byId[p.id] { TaskRow(task: t, board: board, compact: true) }
                        }
                    }
                }
                Card {
                    SectionTitle(text: l.t("pareto.byGoal"))
                    if byGoal.isEmpty { EmptyHint(text: l.t("pareto.empty")) } else {
                        Chart(byGoal, id: \.goal) { g in
                            let goal = g.goal.flatMap { board.goalById[$0] }
                            BarMark(x: .value(l.t("pareto.value"), g.value), y: .value(l.t("task.goal"), goal?.title ?? l.t("common.noGoal")))
                                .foregroundStyle(goal.map { Color(hex: $0.color) } ?? .gray)
                                .annotation(position: .trailing) { Text(String(format: "%.1f", g.value)).font(.caption) }
                        }
                        .frame(height: CGFloat(max(1, byGoal.count)) * 38 + 20)
                    }
                }
            }
            .padding(24)
        }
    }
}

func rtask(_ t: TaskItem, _ board: Board) -> RTask {
    let a = board.a(t)
    return RTask(id: t.uid, status: t.status, parent: t.parentId, top20: a?.top20 ?? false, abcde: t.abcde,
                 quadrant: a?.effectiveQuadrant, completedAt: t.completedAt, estimateMin: t.estimateMin.map(Double.init), frogDate: t.frogDate)
}
