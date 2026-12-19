import SwiftUI
import SwiftData
import FrogCore

struct TodayView: View {
    @Environment(AppStore.self) private var store
    @Environment(PomodoroController.self) private var pomo
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]
    @Query private var logs: [TimeLogItem]

    @State private var quickLetter: Abcde = .A
    @State private var quickTitle = ""
    @State private var showOtherOpen = false
    @State private var committedBanner: String?

    var body: some View {
        let now = Date()
        let board = Board(tasks: tasks, goals: goals, settings: store.settings, now: now)
        let today = board.today
        let capacity = max(30, store.settings.aiPlanCapacityMin)
        let planTasks = board.dailyPlanTasks()
        let snapshot = DailyPlan.todaySnapshot(tasks: planTasks, today: today, capacityMin: capacity)

        let topNonArchived = tasks.filter { $0.parentId == nil && $0.status != .archived }
        let committedTotalCount = (snapshot.frog != nil && snapshot.frog?.status.isOpen == true ? 1 : 0)
            + snapshot.committedOpen.count + snapshot.committedDone.count
        let committedDoneCount = snapshot.committedDone.count
        let todayLogs = logs.filter { Day.ymd($0.start) == today }
        let worked = Int(todayLogs.reduce(0.0) { $0 + Reports.logMinutes(start: $1.start, end: $1.end) }.rounded())
        let tomatoes = todayLogs.filter { $0.kind == .pomodoro && $0.pomodoroCompleted }.count
        let runningManualTaskId = logs.first { $0.end == nil && $0.kind != .pomodoro }?.taskId
        let runningPomoTaskId = pomo.isActive ? pomo.state.task : nil
        let doneToday = board.sortAbcde(topNonArchived.filter {
            $0.status == .done && $0.completedAt.map { Day.ymd($0) } == today
        })

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(today: today)

                if let banner = committedBanner {
                    HStack(spacing: 8) {
                        Text(banner).font(.callout.weight(.semibold)).foregroundStyle(Theme.frog)
                        Spacer()
                        Button { committedBanner = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.borderless)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Theme.frog.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.frog.opacity(0.35)))
                }

                // 1. Primary section at top of page — answers "What do I do today?"
                switch snapshot.mode {
                case .committed:
                    committedTopSection(
                        snapshot: snapshot,
                        board: board,
                        today: today,
                        runningManualTaskId: runningManualTaskId,
                        runningPomoTaskId: runningPomoTaskId
                    )
                case .unplanned:
                    if let suggestion = snapshot.suggestion {
                        unplannedCard(
                            suggestion: suggestion,
                            board: board,
                            planTasks: planTasks,
                            today: today,
                            capacity: capacity
                        )
                    }
                case .allDone:
                    allDoneHero(
                        snapshot: snapshot,
                        hasAnyTasks: !topNonArchived.isEmpty,
                        today: today
                    )
                case .weekend:
                    weekendRestCard(today: today)
                    mondayPreviewCard(snapshot: snapshot, board: board)
                }

                // 2. Workday KPIs (shown on weekdays, or on weekend only if time/pomodoros were logged)
                if snapshot.mode != .weekend || worked > 0 || tomatoes > 0 {
                    kpiRow(
                        committedDone: committedDoneCount,
                        committedTotal: committedTotalCount,
                        remainingMin: snapshot.remainingMinutes,
                        capacity: capacity,
                        worked: worked,
                        tomatoes: tomatoes
                    )
                }

                // 3. Quick add by ABCDE (always accessible, compact single row)
                quickAddCard(mode: snapshot.mode, today: today)

                // 4. Other open tasks — collapsed by default with count
                if !snapshot.otherOpen.isEmpty {
                    otherOpenCard(
                        otherOpen: snapshot.otherOpen,
                        board: board,
                        mode: snapshot.mode,
                        today: today
                    )
                }

                // 5. Done today (compact)
                if !doneToday.isEmpty {
                    Card {
                        SectionTitle(text: "\(l.t("today.doneToday")) (\(doneToday.count))")
                        ForEach(doneToday) { TaskRow(task: $0, board: board, compact: true) }
                    }
                }

                // 6. AI plan card moved to the bottom
                AIPlanCard()

                QuoteView()
            }
            .padding(24)
        }
    }

    // MARK: - Header

    private func header(today: String) -> some View {
        HStack(alignment: .bottom, spacing: 12) {
            PageHeader(page: .today)
            Spacer()
            Chip(text: Fmt.ymdShort(today, language: l.language), color: Theme.frog)
        }
    }

    // MARK: - State 1: Committed

    @ViewBuilder
    private func committedTopSection(
        snapshot: TodaySnapshot,
        board: Board,
        today: String,
        runningManualTaskId: String?,
        runningPomoTaskId: String?
    ) -> some View {
        if let frogRef = snapshot.frog, let frog = board.byId[frogRef.id] {
            FrogHero(
                frog: frog,
                isManualRunning: runningManualTaskId == frog.uid,
                isPomoRunning: runningPomoTaskId == frog.uid,
                onStartStop: { toggleStart(frog, manualRunning: runningManualTaskId == frog.uid, pomoRunning: runningPomoTaskId == frog.uid) }
            )
        }

        let committedTasks = snapshot.committedOpen.compactMap { board.byId[$0.id] }
        if !committedTasks.isEmpty || snapshot.frog == nil {
            let usedDefault = ([snapshot.frog].compactMap { $0 }.filter(\.status.isOpen) + snapshot.committedOpen)
                .contains { DailyPlan.effectiveEstimate($0.estimateMin).isDefault }

            Card(accent: Theme.frog.opacity(0.3)) {
                HStack(alignment: .center, spacing: 8) {
                    SectionTitle(text: l.t("today.committedTitle", ["n": committedTasks.count]))
                    Spacer()
                    if snapshot.remainingMinutes > 0 {
                        Chip(text: l.t("today.remainingTime", ["min": Fmt.minutes(snapshot.remainingMinutes)]), color: Theme.frog)
                    }
                    Button(l.t("today.adjustPlan")) { ui.openPlanning(on: today) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                if snapshot.frog == nil, let first = committedTasks.first {
                    HStack(spacing: 8) {
                        Text("🐸 " + l.t("today.noFrogCommittedHint"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(l.t("today.chooseFrog")) { store.setFrog(first, date: today) }
                            .buttonStyle(.bordered)
                            .tint(Theme.orange)
                            .controlSize(.small)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(Theme.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                }

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(committedTasks.enumerated()), id: \.element.uid) { idx, task in
                        committedTaskRow(
                            index: idx + 1,
                            task: task,
                            board: board,
                            manualRunning: runningManualTaskId == task.uid,
                            pomoRunning: runningPomoTaskId == task.uid
                        )
                    }
                }

                if usedDefault {
                    Text(l.t("planning.defaultEstHint"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func committedTaskRow(
        index: Int,
        task: TaskItem,
        board: Board,
        manualRunning: Bool,
        pomoRunning: Bool
    ) -> some View {
        let a = board.a(task)
        let est = DailyPlan.effectiveEstimate(task.estimateMin)
        let isRunning = manualRunning || pomoRunning

        return HStack(spacing: 8) {
            Text("\(index)")
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 18, alignment: .trailing)

            Button { store.setDone(task, true) } label: {
                Image(systemName: "circle")
                    .foregroundStyle(.secondary)
                    .font(.title3)
            }
            .buttonStyle(.plain)
            .help(l.t("task.markDone"))

            AbcdeBadge(abcde: task.abcde, rank: task.abcdeRank)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                HStack(spacing: 8) {
                    if let s = task.blockStart, !s.isEmpty {
                        let range = task.blockEnd.map { "\(s)–\($0)" } ?? s
                        Chip(text: range, color: .blue)
                    }
                    GoalDot(goal: board.goal(task))
                    if let due = task.dueDate { DueLabel(due: due, urgent: a?.urgent == true) }
                    if task.status == .ai_running || task.status == .review {
                        Chip(text: l.t("status.\(task.statusRaw)"), color: Theme.aiPurple)
                    }
                    let subs = board.children(of: task)
                    if !subs.isEmpty {
                        Text("☰ \(subs.filter { $0.status == .done }.count)/\(subs.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { ui.open(task) }

            Spacer(minLength: 8)

            if task.pomodoros > 0 {
                Text("🍅\(task.pomodoros)").font(.caption).foregroundStyle(.secondary)
            }
            estimateLabel(est)

            if pomoRunning {
                Button { pomo.stop() } label: {
                    Text("🍅 " + l.t("timer.stop"))
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.orange)
                .controlSize(.small)
                .help(l.t("today.runningPomo"))
            } else if manualRunning {
                Button { store.stopTimer() } label: {
                    Text("⏹ " + l.t("timer.stop"))
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.orange)
                .controlSize(.small)
            } else {
                Button { store.startTimer(task: task) } label: {
                    Text("▶ " + l.t("today.start"))
                }
                .buttonStyle(.bordered)
                .tint(Theme.frog)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(
            (isRunning ? Theme.orange.opacity(0.08) : (ui.inspected == task.uid ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.03))),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .contextMenu { TaskMenu(task: task, board: board) }
    }

    // MARK: - State 2: Unplanned (Previous workday forgot to commit)

    private func unplannedCard(
        suggestion: DailyPlanSuggestion,
        board: Board,
        planTasks: [DailyPlanTask],
        today: String,
        capacity: Int
    ) -> some View {
        let ratio = capacity > 0 ? min(1.0, Double(suggestion.plannedMinutes) / Double(capacity)) : 1.0
        let barColor: Color = suggestion.isOverCapacity ? .red : (ratio >= 0.85 ? Theme.orange : Theme.frog)
        let hasItems = suggestion.frog != nil || !suggestion.main.isEmpty
        let usedDefault = ([suggestion.frog].compactMap { $0 } + suggestion.main).contains(where: \.usedDefaultEstimate)
        let overflowCount = suggestion.remaining.filter(\.overCapacity).count

        return Card(accent: suggestion.isOverCapacity ? Color.red.opacity(0.55) : Theme.frog.opacity(0.5)) {
            HStack(alignment: .center) {
                SectionTitle(text: l.t("today.unplannedTitle"))
                Spacer()
                if hasItems {
                    Text(l.t("planning.capacitySummary", ["planned": Fmt.minutes(suggestion.plannedMinutes), "cap": Fmt.minutes(capacity)]))
                        .font(.callout.bold().monospacedDigit())
                        .foregroundStyle(suggestion.isOverCapacity ? .red : .primary)
                }
            }

            Text(l.t("today.unplannedSubtitle"))
                .font(.callout)
                .foregroundStyle(.secondary)

            if hasItems {
                ProgressView(value: ratio).tint(barColor)

                if suggestion.isOverCapacity {
                    Text(l.t("planning.overCapacity", ["over": Fmt.minutes(suggestion.plannedMinutes - capacity)]))
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.red)
                } else if suggestion.hasOverflow && overflowCount > 0 {
                    Text(l.t("planning.overflowHint", ["n": overflowCount]))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let frog = suggestion.frog, let task = board.byId[frog.id] {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("🐸 " + l.t("planning.frog"))
                            .font(.subheadline.bold())
                            .foregroundStyle(Theme.frog)
                        suggestionItemRow(item: frog, task: task, board: board, index: nil)
                    }
                    .padding(12)
                    .background(Theme.frog.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.frog.opacity(0.3)))
                }

                if !suggestion.main.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l.t("planning.mainTasks", ["n": suggestion.main.count]))
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                        ForEach(Array(suggestion.main.enumerated()), id: \.element.id) { idx, item in
                            if let task = board.byId[item.id] {
                                suggestionItemRow(item: item, task: task, board: board, index: idx + 1)
                                    .padding(.vertical, 5)
                                    .padding(.horizontal, 8)
                                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }

                if usedDefault {
                    Text(l.t("planning.defaultEstHint"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Divider()

                HStack(spacing: 10) {
                    Button(l.t("today.adjustPlan")) { ui.openPlanning(on: today) }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button {
                        let draft = DailyPlanDraft.from(suggestion: suggestion, nextWorkday: today)
                        let commit = draft.commitChanges(existingTasks: planTasks)
                        store.commitDailyPlan(commit)
                        committedBanner = l.t("today.committedJustNow", [
                            "n": commit.scheduleOnDate.count,
                            "min": Fmt.minutes(suggestion.plannedMinutes),
                        ])
                    } label: {
                        Text("✓ " + l.t("planning.agree"))
                            .bold()
                            .padding(.horizontal, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.frog)
                    .controlSize(.large)
                }
            } else {
                Text(l.t("today.unplannedNoEligible"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
                HStack {
                    Button(l.t("today.openPlanning")) { ui.openPlanning(on: today) }
                        .buttonStyle(.bordered)
                    Spacer()
                }
            }
        }
    }

    private func suggestionItemRow(item: DailyPlanItem, task: TaskItem, board: Board, index: Int?) -> some View {
        HStack(spacing: 8) {
            if let index {
                Text("\(index)")
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 18, alignment: .trailing)
            }
            AbcdeBadge(abcde: task.abcde, rank: task.abcdeRank)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(index == nil ? .body.weight(.semibold) : .body)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Chip(text: item.reason.shortLabel(language: l.language), color: reasonColor(item.reason))
                    if item.dueOnWeekend && item.reason != .dueWeekend {
                        Chip(text: l.t("planning.dueWeekendTag"), color: Theme.orange)
                    }
                    GoalDot(goal: board.goal(task))
                    if let due = task.dueDate {
                        DueLabel(due: due, urgent: board.a(task)?.urgent == true)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { ui.open(task) }
            Spacer(minLength: 8)
            estimateLabel((item.estimatedMin, item.usedDefaultEstimate))
        }
    }

    // MARK: - State 3: All Done

    private func allDoneHero(snapshot: TodaySnapshot, hasAnyTasks: Bool, today: String) -> some View {
        let nextDayName = Day.weekdayName(snapshot.nextWorkday, language: l.language)
        return VStack(alignment: .leading, spacing: 10) {
            if !snapshot.committedDone.isEmpty {
                Text(l.t("today.allDoneTitle"))
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                Text(l.t("today.allDoneSub", ["n": snapshot.committedDone.count]))
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.88))
                if snapshot.frog?.status == .done {
                    Text("🐸 " + l.t("today.frogDone"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.95))
                }
                HStack(spacing: 10) {
                    Button(l.t("today.planNextWorkday", ["day": nextDayName])) {
                        ui.openPlanning(on: snapshot.nextWorkday)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.orange)
                    if snapshot.noOpenTasksAtAll {
                        Button(l.t("ideas.todayBtn")) { ui.page = .ideas }
                            .buttonStyle(.bordered)
                            .tint(.white)
                    }
                }
                .padding(.top, 2)
            } else {
                Text(hasAnyTasks ? l.t("ideas.todayTitle") : l.t("today.allClearTitle"))
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                Text(hasAnyTasks ? l.t("ideas.todayText") : l.t("today.allClearSub"))
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.88))
                HStack(spacing: 10) {
                    if hasAnyTasks {
                        Button(l.t("ideas.todayBtn")) { ui.page = .ideas }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.orange)
                    }
                    Button(l.t("common.newTask")) { ui.newTask = NewTaskRequest(plannedDate: today) }
                        .buttonStyle(.bordered)
                        .tint(.white)
                }
                .padding(.top, 2)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Theme.navy, Color(hex: "#24503A")], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 14)
        )
    }

    // MARK: - State 4: Weekend

    private func weekendRestCard(today: String) -> some View {
        let weekdayName = Day.weekdayName(today, language: l.language)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(l.t("today.weekendTitle"))
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                Spacer()
                Text(Fmt.ymdShort(today, language: l.language))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .foregroundStyle(.white.opacity(0.9))
                    .background(.white.opacity(0.16), in: Capsule())
            }
            Text(l.t("today.weekendSub", ["day": weekdayName]))
                .font(.callout)
                .foregroundStyle(.white.opacity(0.88))
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(hex: "#254E58"), Color(hex: "#2E6F5E")], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 14)
        )
    }

    private func mondayPreviewCard(snapshot: TodaySnapshot, board: Board) -> some View {
        let monFrogTask = snapshot.mondayFrog.flatMap { board.byId[$0.id] }
        let monMainTasks = snapshot.mondayMain.compactMap { board.byId[$0.id] }
        let hasMondayPlan = monFrogTask != nil || !monMainTasks.isEmpty
        let usedDefault = ([snapshot.mondayFrog].compactMap { $0 } + snapshot.mondayMain)
            .contains { DailyPlan.effectiveEstimate($0.estimateMin).isDefault }

        return Card(accent: Theme.frog.opacity(0.3)) {
            HStack(spacing: 8) {
                SectionTitle(text: l.t("today.mondayPlanTitle"))
                Chip(text: Fmt.ymdShort(snapshot.nextWorkday, language: l.language), color: .blue)
                Spacer()
                if snapshot.mondayMinutes > 0 {
                    Text(Fmt.minutes(snapshot.mondayMinutes))
                        .font(.callout.bold().monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if hasMondayPlan {
                if let monFrog = monFrogTask {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(l.t("today.mondayFrogTag"))
                            .font(.caption.bold())
                            .foregroundStyle(Theme.frog)
                        mondayRow(task: monFrog, board: board, index: nil)
                    }
                    .padding(10)
                    .background(Theme.frog.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.frog.opacity(0.25)))
                }

                if !monMainTasks.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(monMainTasks.enumerated()), id: \.element.uid) { idx, task in
                            mondayRow(task: task, board: board, index: idx + 1)
                                .padding(.vertical, 5)
                                .padding(.horizontal, 8)
                                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }

                if usedDefault {
                    Text(l.t("planning.defaultEstHint"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(l.t("today.mondayEmpty"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            }
        }
    }

    private func mondayRow(task: TaskItem, board: Board, index: Int?) -> some View {
        let est = DailyPlan.effectiveEstimate(task.estimateMin)
        return HStack(spacing: 8) {
            if let index {
                Text("\(index)")
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 18, alignment: .trailing)
            }
            AbcdeBadge(abcde: task.abcde, rank: task.abcdeRank)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(index == nil ? .body.weight(.semibold) : .body)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    GoalDot(goal: board.goal(task))
                    if let due = task.dueDate {
                        DueLabel(due: due, urgent: board.a(task)?.urgent == true)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { ui.open(task) }
            Spacer(minLength: 8)
            estimateLabel(est)
        }
    }

    // MARK: - KPIs

    private func kpiRow(
        committedDone: Int,
        committedTotal: Int,
        remainingMin: Int,
        capacity: Int,
        worked: Int,
        tomatoes: Int
    ) -> some View {
        HStack(spacing: 12) {
            KPI(
                label: l.t("today.progress"),
                value: committedTotal == 0 ? "—" : "\(committedDone)/\(committedTotal)",
                sub: committedTotal == 0 ? nil : "\(Int((Double(committedDone) / Double(committedTotal) * 100).rounded()))%",
                tint: Theme.frog
            )
            KPI(
                label: l.t("today.plannedMin"),
                value: Fmt.minutes(remainingMin),
                sub: remainingMin > capacity ? "⚠ > \(Fmt.minutes(capacity))" : nil
            )
            KPI(label: l.t("today.worked"), value: Fmt.minutes(worked))
            KPI(label: l.t("today.tomatoes"), value: "🍅 \(tomatoes)")
        }
    }

    // MARK: - Quick Add by ABCDE

    private func quickAddCard(mode: TodayMode, today: String) -> some View {
        let assignToday = (mode == .committed || mode == .allDone)
        return Card {
            HStack(spacing: 8) {
                Text(l.t("today.quickAddTitle"))
                    .font(.subheadline.bold())
                Spacer()
                Chip(
                    text: assignToday ? l.t("today.quickAddToToday") : l.t("today.quickAddToBacklog"),
                    color: assignToday ? Theme.frog : .secondary
                )
            }
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach([Abcde.A, .B, .C, .D], id: \.self) { letter in
                        let active = (quickLetter == letter)
                        Button {
                            quickLetter = letter
                        } label: {
                            Text(letter.rawValue)
                                .font(.caption.bold().monospaced())
                                .frame(width: 24, height: 22)
                                .foregroundStyle(active ? .white : Theme.abcde(letter))
                                .background(
                                    active ? Theme.abcde(letter) : Theme.abcde(letter).opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: 5)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(l.t("abcde.\(letter.rawValue)"))
                    }
                }

                TextField(l.t("task.quickAdd", ["letter": quickLetter.rawValue]), text: $quickTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { submitQuickAdd(plannedDate: assignToday ? today : nil) }

                Button {
                    submitQuickAdd(plannedDate: assignToday ? today : nil)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                }
                .buttonStyle(.borderless)
                .tint(Theme.frog)
                .disabled(quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func submitQuickAdd(plannedDate: String?) {
        let text = quickTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        store.newTask(title: text, abcde: quickLetter, plannedDate: plannedDate)
        quickTitle = ""
    }

    // MARK: - Collapsed Other Open Tasks

    private func otherOpenCard(otherOpen: [DailyPlanTask], board: Board, mode: TodayMode, today: String) -> some View {
        let otherTasks = otherOpen.compactMap { board.byId[$0.id] }
        let canPullToToday = (mode == .committed || mode == .allDone)

        return Card {
            DisclosureGroup(isExpanded: $showOtherOpen) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach([Abcde?.some(.A), .some(.B), .some(.C), .some(.D), .some(.E), nil], id: \.self) { letter in
                        let group = otherTasks.filter { $0.abcde == letter }
                        if !group.isEmpty {
                            Text(letter.map { l.t("abcde.\($0.rawValue)") } ?? l.t("abcde.none"))
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.abcde(letter))
                                .padding(.top, 8)
                            ForEach(group) { task in
                                HStack(spacing: 6) {
                                    TaskRow(task: task, board: board)
                                    if canPullToToday {
                                        Button {
                                            task.plannedDate = today
                                            store.touch(task)
                                        } label: {
                                            Image(systemName: "plus.circle")
                                                .foregroundStyle(Theme.frog)
                                        }
                                        .buttonStyle(.borderless)
                                        .help(l.t("today.addToToday"))
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.top, 4)
            } label: {
                SectionTitle(text: l.t("today.otherOpenTitle", ["n": otherTasks.count]))
            }
        }
    }

    // MARK: - Helpers

    private func toggleStart(_ task: TaskItem, manualRunning: Bool, pomoRunning: Bool) {
        if pomoRunning {
            pomo.stop()
        } else if manualRunning {
            store.stopTimer()
        } else {
            store.startTimer(task: task)
        }
    }

    private func estimateLabel(_ est: (minutes: Int, isDefault: Bool)) -> some View {
        Text((est.isDefault ? "~" : "") + Fmt.minutes(est.minutes))
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }

    private func reasonColor(_ reason: DailyPlanReason) -> Color {
        switch reason {
        case .chosenFrog: return Theme.frog
        case .scheduled: return .blue
        case .overdue: return .red
        case .dueOnDate, .dueWeekend: return Theme.orange
        case .carryover: return .orange
        case .priorityA: return Theme.abcde(.A)
        case .priorityB: return Theme.abcde(.B)
        case .priorityC: return Theme.abcde(.C)
        case .highValue: return Theme.orange
        case .delegate: return Theme.abcde(.D)
        case .eliminate: return Theme.abcde(.E)
        }
    }
}

/// 🐸 Frog of the day hero card (for a committed frog).
struct FrogHero: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    let frog: TaskItem
    let isManualRunning: Bool
    let isPomoRunning: Bool
    let onStartStop: () -> Void

    var body: some View {
        let est = DailyPlan.effectiveEstimate(frog.estimateMin)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(l.t("today.frogTitle"))
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                if let s = frog.blockStart, !s.isEmpty {
                    let range = frog.blockEnd.map { "\(s)–\($0)" } ?? s
                    Text(range)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .foregroundStyle(.white)
                        .background(.white.opacity(0.18), in: Capsule())
                }
                Text((est.isDefault ? "~" : "") + Fmt.minutes(est.minutes))
                    .font(.callout.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white.opacity(0.88))
            }

            Text(frog.title)
                .font(.title.bold())
                .foregroundStyle(.white)
                .strikethrough(frog.status == .done)
                .contentShape(Rectangle())
                .onTapGesture { ui.open(frog) }

            if !frog.consequence.isEmpty {
                Text("⚠ " + frog.consequence)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.82))
            }

            HStack(spacing: 10) {
                if frog.status == .done {
                    Text(l.t("today.frogDone"))
                        .font(.headline)
                        .foregroundStyle(.white)
                } else {
                    Button { ui.frogMode = frog.uid } label: {
                        Text("🐸 " + l.t("today.eatNow"))
                            .bold()
                            .padding(.horizontal, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.orange)
                    .controlSize(.large)

                    Button(action: onStartStop) {
                        if isPomoRunning {
                            Text("🍅 " + l.t("timer.stop"))
                        } else if isManualRunning {
                            Text("⏹ " + l.t("timer.stop"))
                        } else {
                            Text("▶ " + l.t("today.start"))
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .controlSize(.large)

                    Button(l.t("task.markDone")) { store.setDone(frog, true) }
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .controlSize(.large)
                }
                Spacer()
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Theme.navy, Color(hex: "#24503A")], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 14)
        )
    }
}
