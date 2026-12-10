import SwiftUI
import SwiftData
import FrogCore

struct MatrixView: View {
    @Environment(AppStore.self) private var store
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]

    var body: some View {
        let board = Board(tasks: tasks, goals: goals, settings: store.settings)
        let open = board.openTop
        VStack(alignment: .leading, spacing: 14) {
            PageHeader(page: .matrix)
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    QuadrantBox(q: .Q1, tasks: open.filter { board.a($0)?.effectiveQuadrant == .Q1 }, board: board)
                    QuadrantBox(q: .Q2, tasks: open.filter { board.a($0)?.effectiveQuadrant == .Q2 }, board: board)
                }
                GridRow {
                    QuadrantBox(q: .Q3, tasks: open.filter { board.a($0)?.effectiveQuadrant == .Q3 }, board: board)
                    QuadrantBox(q: .Q4, tasks: open.filter { board.a($0)?.effectiveQuadrant == .Q4 }, board: board)
                }
            }
        }
        .padding(24)
    }
}

struct QuadrantBox: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let q: Quadrant
    let tasks: [TaskItem]
    let board: Board
    @State private var targeted = false

    var body: some View {
        let color = Theme.quadrant(q)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(q.rawValue).font(.headline).foregroundStyle(color)
                Text(l.t("quadrant.\(q.rawValue)")).font(.headline)
                Text("· " + l.t("quadrant.\(q.rawValue)s")).foregroundStyle(.secondary)
                Spacer()
                Text("\(tasks.count)").foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(tasks) { t in
                        HStack(spacing: 4) {
                            TaskRow(task: t, board: board, showQuadrant: false, compact: true)
                            if t.quadrant != nil {
                                Button { t.quadrant = nil; store.touch(t) } label: { Image(systemName: "arrow.uturn.backward") }
                                    .buttonStyle(.borderless).help(l.t("quadrant.resetAuto"))
                            }
                            if q == .Q4 {
                                Button(l.t("matrix.archive")) { store.archive(t) }.controlSize(.small)
                            }
                            if q == .Q3 {
                                Button(l.t("matrix.delegateAI")) { ui.open(t) }.controlSize(.small)
                                    .help(l.t("common.phaseSoon", ["phase": 4]))
                            }
                        }
                        .draggable(t.uid)
                    }
                    if tasks.isEmpty { EmptyHint(text: l.t("matrix.empty")) }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(color.opacity(targeted ? 0.18 : 0.07), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color.opacity(targeted ? 0.8 : 0.3), lineWidth: targeted ? 2 : 1))
        .dropDestination(for: String.self) { ids, _ in
            for id in ids { if let t = board.byId[id] { t.quadrant = q; store.touch(t) } }
            return !ids.isEmpty
        } isTargeted: { targeted = $0 }
    }
}
