import SwiftUI
import SwiftData
import FrogCore

/// Time-blocking week: 7 columns × 30-minute slots 06:00–22:00, all-day row, unscheduled list; drag & drop everywhere.
struct WeekView: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]
    @State private var weekStart = Day.weekStart(Day.ymd())
    static let slotH: CGFloat = 24
    static let gutter: CGFloat = 46

    var body: some View {
        let board = Board(tasks: tasks, goals: goals, settings: store.settings)
        let days = (0..<7).map { Day.addDays(weekStart, $0) }
        let names = l.list("reports.days")
        let unscheduled = board.openTop.filter { $0.plannedDate == nil }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom) {
                PageHeader(page: .week)
                Spacer()
                Button { weekStart = Day.addDays(weekStart, -7) } label: { Image(systemName: "chevron.left") }
                Text(l.t("reports.week", ["start": Fmt.ymdShort(days[0]), "end": Fmt.ymdShort(days[6])])).monospacedDigit()
                Button { weekStart = Day.addDays(weekStart, 7) } label: { Image(systemName: "chevron.right") }
                Button(l.t("common.today")) { weekStart = Day.weekStart(Day.ymd()) }
            }
            Text(l.t("week.hint")).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 12) {
                // unscheduled list (drop here = remove from the calendar)
                VStack(alignment: .leading, spacing: 6) {
                    Text(l.t("week.unscheduled") + " (\(unscheduled.count))").font(.headline)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(unscheduled) { t in
                                HStack(spacing: 6) {
                                    AbcdeBadge(abcde: t.abcde, rank: t.abcdeRank)
                                    Text(t.title).font(.callout).lineLimit(2)
                                    Spacer(minLength: 0)
                                    Text(Fmt.minutes(WeekGrid.blockDuration(t.estimateMin.map(Double.init)))).font(.caption2).foregroundStyle(.secondary)
                                }
                                .padding(6)
                                .background(Theme.abcde(t.abcde).opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                                .onTapGesture { ui.open(t) }
                                .draggable(t.uid)
                            }
                        }
                    }
                }
                .frame(width: 230)
                .padding(10)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                .dropDestination(for: String.self) { ids, _ in
                    for id in ids { if let t = board.byId[id] { t.plannedDate = nil; t.blockStart = nil; t.blockEnd = nil; store.touch(t) } }
                    return true
                }

                VStack(spacing: 0) {
                    // header + all-day row
                    HStack(spacing: 0) {
                        Text(l.t("week.allDay")).font(.caption2).foregroundStyle(.secondary).frame(width: Self.gutter)
                        ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                            VStack(spacing: 2) {
                                Text("\(i < names.count ? names[i] : "") \(String(d.suffix(2)))/\(String(d.dropFirst(5).prefix(2)))")
                                    .font(.caption.bold()).foregroundStyle(d == board.today ? Theme.orange : .primary)
                                AllDayCell(day: d, tasks: board.tasks.filter { $0.parentId == nil && $0.plannedDate == d && $0.blockStart == nil
                                    && $0.status != .archived }, board: board)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    Divider()
                    ScrollViewReader { proxy in
                        ScrollView {
                            HStack(alignment: .top, spacing: 0) {
                                VStack(spacing: 0) {
                                    ForEach(0..<((WeekGrid.dayEnd - WeekGrid.dayStart) / WeekGrid.slot), id: \.self) { i in
                                        Text(i % 2 == 0 ? HM.fromMin(WeekGrid.dayStart + i * WeekGrid.slot) : "")
                                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                                            .frame(width: Self.gutter, height: Self.slotH, alignment: .topTrailing)
                                            .padding(.trailing, 4)
                                            .id("slot\(i)")
                                    }
                                }
                                ForEach(days, id: \.self) { d in DayColumn(day: d, board: board) }
                            }
                        }
                        .onAppear { proxy.scrollTo("slot\(max(0, (HM.minutesOfDay(Date()) - WeekGrid.dayStart) / 30 - 2))", anchor: .top) }
                    }
                }
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(24)
    }
}

private struct AllDayCell: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    let day: String
    let tasks: [TaskItem]
    let board: Board
    @State private var targeted = false
    var body: some View {
        VStack(spacing: 2) {
            ForEach(tasks) { t in
                Text(t.title).font(.caption2).lineLimit(1)
                    .padding(.horizontal, 4).padding(.vertical, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.abcde(t.abcde).opacity(0.25), in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(t.frogDate == day ? Theme.orange : .clear, lineWidth: 1.5))
                    .onTapGesture { ui.open(t) }
                    .draggable(t.uid)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .top)
        .padding(2)
        .background(targeted ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.03))
        .dropDestination(for: String.self) { ids, _ in
            for id in ids { if let t = board.byId[id] { t.plannedDate = day; t.blockStart = nil; t.blockEnd = nil; store.touch(t) } }
            return true
        } isTargeted: { targeted = $0 }
    }
}

private struct DayColumn: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    let day: String
    let board: Board
    @State private var hoverSlot: Int?

    var body: some View {
        let slots = (WeekGrid.dayEnd - WeekGrid.dayStart) / WeekGrid.slot
        let h = WeekView.slotH
        let dayTasks = board.tasks.filter { $0.parentId == nil && $0.plannedDate == day && $0.blockStart != nil && $0.status != .archived }
        let laid = WeekGrid.layoutDay(dayTasks.map { (id: $0.uid, start: $0.blockStart ?? "", end: $0.blockEnd ?? "") })
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // slot lines
                VStack(spacing: 0) {
                    ForEach(0..<slots, id: \.self) { i in
                        Rectangle().fill(hoverSlot == i ? Color.accentColor.opacity(0.2) : .clear)
                            .frame(height: h)
                            .overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(i % 2 == 0 ? 0.1 : 0.04)).frame(height: 1) }
                    }
                }
                ForEach(laid, id: \.id) { b in
                    if let t = board.byId[b.id], let g = WeekGrid.geometry(startMin: b.startMin, endMin: b.endMin) {
                        let w = (geo.size.width - 4) / CGFloat(b.lanes)
                        BlockView(task: t, start: t.blockStart ?? "", isFrog: t.frogDate == day, compact: g.height <= 1)
                            .frame(width: w - 2, height: max(h - 2, CGFloat(g.height) * h - 2))
                            .offset(x: 2 + CGFloat(b.lane) * w, y: CGFloat(g.top) * h + 1)
                            .onTapGesture { ui.open(t) }
                            .draggable(t.uid)
                    }
                }
                if day == board.today, let off = WeekGrid.nowOffset() {
                    Rectangle().fill(.red).frame(height: 2).offset(y: CGFloat(off) * h)
                        .overlay(alignment: .leading) { Circle().fill(.red).frame(width: 7, height: 7).offset(x: -3, y: CGFloat(off) * h) }
                }
            }
        }
        .frame(height: CGFloat(slots) * h)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) { Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1) }
        .background(day == board.today ? Theme.orange.opacity(0.04) : .clear)
        .dropDestination(for: String.self) { ids, loc in
            hoverSlot = nil
            let startMin = WeekGrid.dayStart + Int(loc.y / h) * WeekGrid.slot
            for id in ids {
                guard let t = board.byId[id] else { continue }
                // keep the length of an existing block, else the estimate rounded up to 30 min
                var dur = WeekGrid.blockDuration(t.estimateMin.map(Double.init))
                if let s = HM.toMin(t.blockStart), let e = HM.toMin(t.blockEnd), e > s { dur = e - s }
                let blk = WeekGrid.dropBlock(startMin: startMin, durationMin: dur)
                t.plannedDate = day; t.blockStart = blk.start; t.blockEnd = blk.end
                store.touch(t)
            }
            return true
        } isTargeted: { if !$0 { hoverSlot = nil } }
    }
}

private struct BlockView: View {
    let task: TaskItem
    let start: String
    let isFrog: Bool
    let compact: Bool
    var body: some View {
        let c = Theme.abcde(task.abcde)
        Group {
            if compact {
                Text("\(start) \(task.title)").lineLimit(1)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(task.blockStart ?? "")–\(task.blockEnd ?? "")").font(.caption2.monospacedDigit()).opacity(0.8)
                    Text((isFrog ? "🐸 " : "") + task.title).lineLimit(3)
                }
            }
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(.white)
        .strikethrough(task.status == .done)
        .padding(.horizontal, 4).padding(.vertical, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(c.opacity(task.status == .done ? 0.4 : 0.85), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(isFrog ? Theme.orange : .clear, lineWidth: 2))
    }
}
