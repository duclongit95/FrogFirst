import SwiftUI
import SwiftData
import FrogCore

/// Close-of-day planning flow (10/90 rule): review carryover, suggested frog & main tasks,
/// tweak lightly (drop/swap), and commit plannedDate + frogDate in one click.
struct PlanningView: View {
    @Environment(AppStore.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(L10n.self) private var l
    @Query private var tasks: [TaskItem]
    @Query private var goals: [GoalItem]

    @State private var date: Date = PlanningView.defaultDate()
    @State private var draft: DailyPlanDraft?
    @State private var committedBanner: String?
    @State private var pickerTaskId: String?
    @State private var customDate: Date = Day.nextWorkday(Date())
    @State private var showRemaining = true

    static func defaultDate(now: Date = Date()) -> Date {
        DailyPlan.defaultPlanDate(now: now)
    }

    var body: some View {
        let now = Date()
        let board = Board(tasks: tasks, goals: goals, settings: store.settings, now: now)
        let today = board.today
        let nextWork = Day.nextWorkday(today)
        let day = Day.ymd(date)
        let capacity = max(30, store.settings.aiPlanCapacityMin)
        let planTasks = board.dailyPlanTasks()
        let suggestion = DailyPlan.suggest(tasks: planTasks, date: day, capacityMin: capacity)
        let weekendWarnings = DailyPlan.fridayWeekendWarnings(tasks: planTasks, targetDate: day, now: now)

        let activeDraft: DailyPlanDraft = {
            if var d = draft, d.date == day, d.capacityMin == capacity {
                let openIds = Set(planTasks.filter(\.isOpenTopLevel).map(\.id))
                let carryIds = Set(suggestion.carryover.map(\.id))
                d.reconcile(validOpenIds: openIds, carryoverIds: carryIds)
                return d
            }
            return DailyPlanDraft.from(suggestion: suggestion, nextWorkday: nextWork)
        }()

        let itemById: [String: DailyPlanItem] = {
            var map: [String: DailyPlanItem] = [:]
            if let f = suggestion.frog { map[f.id] = f }
            for x in suggestion.main { map[x.id] = x }
            for x in suggestion.remaining { map[x.id] = x }
            for x in suggestion.carryover where map[x.id] == nil { map[x.id] = x }
            return map
        }()

        let estimatesById = itemById.mapValues(\.estimatedMin)
        let plannedMin = activeDraft.plannedMinutes(estimatesById: estimatesById)
        let overCapacity = activeDraft.isOverCapacity(estimatesById: estimatesById)
        let draftFrog = activeDraft.frogId.flatMap { itemById[$0] }
        let draftMain = activeDraft.mainIds.compactMap { itemById[$0] }
        let plannedSet = Set(activeDraft.plannedIds)

        let orderedAll: [DailyPlanItem] = {
            var list: [DailyPlanItem] = []
            if let f = suggestion.frog { list.append(f) }
            list.append(contentsOf: suggestion.main)
            list.append(contentsOf: suggestion.remaining)
            return list
        }()
        let draftRemaining = orderedAll.filter { !plannedSet.contains($0.id) }
        let commit = activeDraft.commitChanges(existingTasks: planTasks)
        let doneOnDay = board.sortAbcde(tasks.filter {
            $0.parentId == nil && $0.status == .done && ($0.plannedDate == day || $0.frogDate == day)
        })
        let dayName = Day.weekdayName(day, language: l.language)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(day: day, dayName: dayName, today: today, nextWork: nextWork)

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

                if !weekendWarnings.isEmpty {
                    weekendWarningCard(warnings: weekendWarnings, board: board, activeDraft: activeDraft, plannedSet: plannedSet)
                }

                if !suggestion.carryover.isEmpty {
                    carryoverCard(items: suggestion.carryover, board: board, today: today, nextWork: nextWork, day: day, activeDraft: activeDraft)
                }

                proposedPlanCard(
                    day: day,
                    dayName: dayName,
                    capacity: capacity,
                    plannedMin: plannedMin,
                    overCapacity: overCapacity,
                    hasOverflow: suggestion.hasOverflow,
                    overflowCount: suggestion.remaining.filter(\.overCapacity).count,
                    frog: draftFrog,
                    main: draftMain,
                    remaining: draftRemaining,
                    board: board,
                    activeDraft: activeDraft,
                    commit: commit
                )

                remainingCard(items: draftRemaining, board: board, activeDraft: activeDraft, nextWork: nextWork)

                if !doneOnDay.isEmpty {
                    Card {
                        SectionTitle(text: l.t("planning.doneOnDay", ["n": doneOnDay.count]))
                        ForEach(doneOnDay) { t in
                            TaskRow(task: t, board: board, showQuadrant: false, compact: true)
                        }
                    }
                }
            }
            .padding(24)
        }
        .onAppear {
            if let target = ui.planningDate {
                date = target
                ui.planningDate = nil
            }
        }
        .onChange(of: ui.planningDate) { _, target in
            if let target {
                date = target
                ui.planningDate = nil
            }
        }
        .onChange(of: date) {
            draft = nil
            committedBanner = nil
            pickerTaskId = nil
        }
    }

    // MARK: - Header

    private func header(day: String, dayName: String, today: String, nextWork: String) -> some View {
        let nextName = capitalizeFirst(Day.weekdayName(nextWork, language: l.language))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 12) {
                PageHeader(page: .planning)
                Spacer()
                HStack(spacing: 6) {
                    quickDayButton(title: l.t("common.today"), targetYmd: today, currentYmd: day)
                    quickDayButton(title: nextName, targetYmd: nextWork, currentYmd: day)
                    DatePicker("", selection: $date, displayedComponents: .date)
                        .labelsHidden()
                        .help(l.t("planning.date"))
                }
            }

            HStack(spacing: 8) {
                Text(l.t("planning.commitFor", ["day": dayName]))
                    .font(.title3.bold())
                Chip(text: Fmt.dayMonth(day), color: Theme.frog)
                if day == today {
                    Chip(text: l.t("common.today"), color: Theme.orange)
                } else if day == nextWork {
                    Chip(text: l.t("planning.nextWorkday"), color: .blue)
                }
                Spacer()
                Text("💡 " + l.t("planning.tip"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func quickDayButton(title: String, targetYmd: String, currentYmd: String) -> some View {
        let selected = (targetYmd == currentYmd)
        return Button(title) {
            if let d = Day.parse(targetYmd) { date = d }
        }
        .buttonStyle(.bordered)
        .tint(selected ? Theme.frog : .secondary)
        .controlSize(.small)
    }

    // MARK: - Friday Afternoon Weekend Deadline Warning

    private func weekendWarningCard(warnings: [DailyPlanTask], board: Board, activeDraft: DailyPlanDraft, plannedSet: Set<String>) -> some View {
        Card(accent: Theme.orange.opacity(0.65)) {
            HStack(spacing: 8) {
                Text(l.t("planning.weekendWarnTitle", ["n": warnings.count]))
                    .font(.headline)
                    .foregroundStyle(Theme.orange)
                Spacer()
            }
            Text(l.t("planning.weekendWarnHint"))
                .font(.callout)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(warnings) { w in
                    if let t = board.byId[w.id] {
                        HStack(spacing: 8) {
                            AbcdeBadge(abcde: t.abcde, rank: t.abcdeRank)
                            Text(t.title)
                                .lineLimit(1)
                                .contentShape(Rectangle())
                                .onTapGesture { ui.open(t) }
                            Spacer()
                            if let due = t.dueDate {
                                Chip(text: Fmt.ymdShort(Day.ymd(due), language: l.language), color: Theme.orange)
                            }
                            estimateLabel(DailyPlan.effectiveEstimate(t.estimateMin))
                            if plannedSet.contains(t.uid) {
                                Chip(text: l.t("planning.inPlan"), color: Theme.frog)
                            } else {
                                Button {
                                    mutateDraft(activeDraft) { $0.addToPlan(t.uid) }
                                } label: {
                                    Label(l.t("planning.add"), systemImage: "plus.circle.fill")
                                        .labelStyle(.iconOnly)
                                }
                                .buttonStyle(.borderless)
                                .help(l.t("planning.add"))
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    // MARK: - Carryover (Unfinished Today & Earlier)

    private func carryoverCard(items: [DailyPlanItem], board: Board, today: String, nextWork: String, day: String, activeDraft: DailyPlanDraft) -> some View {
        Card(accent: Color.orange.opacity(0.35)) {
            HStack {
                SectionTitle(text: "\(l.t("planning.carryoverTitle")) (\(items.count))")
                Spacer()
                Text(l.t("planning.carryoverHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(items) { item in
                    if let task = board.byId[item.id] {
                        carryoverRow(item: item, task: task, today: today, nextWork: nextWork, day: day, activeDraft: activeDraft)
                    }
                }
            }
        }
    }

    private func carryoverRow(item: DailyPlanItem, task: TaskItem, today: String, nextWork: String, day: String, activeDraft: DailyPlanDraft) -> some View {
        let choice = activeDraft.carryoverChoices[item.id]
        let originYmd = task.plannedDate ?? task.frogDate ?? ""
        let originText = originYmd == today
            ? l.t("common.today")
            : Fmt.ymdShort(originYmd, language: l.language)

        let isNext = (choice == .nextWorkday)
        let isBacklog = (choice == .backlog)
        let otherPicked: String? = {
            if case .otherDate(let d) = choice { return d }
            return nil
        }()

        let nextTitle = "\(l.t("planning.carryNext")) (\(Day.shortWeekday(nextWork, language: l.language)))"
        let otherTitle = otherPicked.map { "→ \(Fmt.ymdShort($0, language: l.language))" } ?? l.t("planning.carryOther")

        return HStack(spacing: 8) {
            AbcdeBadge(abcde: task.abcde, rank: task.abcdeRank)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .lineLimit(1)
                    .contentShape(Rectangle())
                    .onTapGesture { ui.open(task) }
                HStack(spacing: 6) {
                    Chip(text: l.t("planning.fromDate", ["date": originText]), color: originYmd < today ? .red : Theme.orange)
                    estimateLabel((item.estimatedMin, item.usedDefaultEstimate))
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                choiceButton(title: nextTitle, active: isNext, tint: Theme.frog) {
                    mutateDraft(activeDraft) { $0.setCarryover(item.id, choice: .nextWorkday) }
                }
                choiceButton(title: otherTitle, active: otherPicked != nil, tint: .blue) {
                    let seed = otherPicked.flatMap(Day.parse) ?? Day.parse(Day.nextWorkday(day)) ?? Day.nextWorkday(date)
                    customDate = seed
                    pickerTaskId = item.id
                }
                .popover(isPresented: Binding(
                    get: { pickerTaskId == item.id },
                    set: { if !$0 && pickerTaskId == item.id { pickerTaskId = nil } }
                )) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(l.t("planning.carryPickDate")).font(.headline)
                        DatePicker("", selection: $customDate, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                        HStack {
                            Spacer()
                            Button(l.t("common.cancel")) { pickerTaskId = nil }
                            Button(l.t("common.apply")) {
                                let picked = Day.ymd(customDate)
                                mutateDraft(activeDraft) { $0.setCarryover(item.id, choice: .otherDate(picked)) }
                                pickerTaskId = nil
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(14)
                }
                choiceButton(title: l.t("planning.carryBacklog"), active: isBacklog, tint: .secondary) {
                    mutateDraft(activeDraft) { $0.setCarryover(item.id, choice: .backlog) }
                }
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
    }

    private func choiceButton(title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .tint(active ? tint : .primary.opacity(0.45))
            .controlSize(.small)
            .fontWeight(active ? .semibold : .regular)
    }

    // MARK: - Proposed Plan (Frog + Main + Total + Agree)

    private func proposedPlanCard(
        day: String,
        dayName: String,
        capacity: Int,
        plannedMin: Int,
        overCapacity: Bool,
        hasOverflow: Bool,
        overflowCount: Int,
        frog: DailyPlanItem?,
        main: [DailyPlanItem],
        remaining: [DailyPlanItem],
        board: Board,
        activeDraft: DailyPlanDraft,
        commit: DailyPlanCommit
    ) -> some View {
        let usedDefault = ([frog].compactMap { $0 } + main).contains(where: \.usedDefaultEstimate)
        let ratio = capacity > 0 ? min(1.0, Double(plannedMin) / Double(capacity)) : 1.0
        let barColor: Color = overCapacity ? .red : (ratio >= 0.85 ? Theme.orange : Theme.frog)

        return Card(accent: overCapacity ? Color.red.opacity(0.55) : Theme.frog.opacity(0.45)) {
            HStack(alignment: .center) {
                SectionTitle(text: l.t("planning.suggestedTitle", ["day": dayName]))
                Spacer()
                Text(l.t("planning.capacitySummary", ["planned": Fmt.minutes(plannedMin), "cap": Fmt.minutes(capacity)]))
                    .font(.callout.bold().monospacedDigit())
                    .foregroundStyle(overCapacity ? .red : .primary)
            }

            ProgressView(value: ratio)
                .tint(barColor)

            if overCapacity {
                Text(l.t("planning.overCapacity", ["over": Fmt.minutes(plannedMin - capacity)]))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.red)
            } else if hasOverflow && !activeDraft.isEdited && overflowCount > 0 {
                Text(l.t("planning.overflowHint", ["n": overflowCount]))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Frog slot
            frogSection(frog: frog, main: main, remaining: remaining, board: board, activeDraft: activeDraft)

            // Main tasks list
            VStack(alignment: .leading, spacing: 6) {
                Text(l.t("planning.mainTasks", ["n": main.count]))
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)

                if main.isEmpty && frog == nil {
                    EmptyHint(text: l.t("planning.empty"))
                } else if main.isEmpty {
                    Text("—").font(.callout).foregroundStyle(.secondary).padding(.leading, 4)
                } else {
                    ForEach(main) { item in
                        if let task = board.byId[item.id] {
                            mainTaskRow(item: item, task: task, remaining: remaining, board: board, activeDraft: activeDraft)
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
                if activeDraft.isEdited {
                    Button(l.t("planning.reset")) {
                        draft = nil
                        committedBanner = nil
                    }
                    .controlSize(.regular)
                }
                Spacer()
                Button {
                    let result = activeDraft.commitChanges(existingTasks: board.dailyPlanTasks())
                    store.commitDailyPlan(result)
                    draft = nil
                    committedBanner = l.t("planning.committed", [
                        "day": dayName,
                        "n": result.scheduleOnDate.count,
                        "min": Fmt.minutes(plannedMin),
                    ])
                } label: {
                    Text("✓ " + l.t("planning.agree"))
                        .bold()
                        .padding(.horizontal, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.frog)
                .controlSize(.large)
                .disabled(commit.isEmpty)
            }
        }
    }

    private func frogSection(
        frog: DailyPlanItem?,
        main: [DailyPlanItem],
        remaining: [DailyPlanItem],
        board: Board,
        activeDraft: DailyPlanDraft
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("🐸 " + l.t("planning.frog"))
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.frog)
                Spacer()
                if let frog {
                    Menu(l.t("planning.swap")) {
                        if !main.isEmpty {
                            Section(l.t("planning.swapFromMain")) {
                                ForEach(main) { cand in
                                    Button(swapMenuLabel(cand, board: board)) {
                                        mutateDraft(activeDraft) { $0.swapFrog(to: cand.id) }
                                    }
                                }
                            }
                        }
                        if !remaining.isEmpty {
                            Section(l.t("planning.swapFromRemaining")) {
                                ForEach(remaining) { cand in
                                    Button(swapMenuLabel(cand, board: board)) {
                                        mutateDraft(activeDraft) { $0.swapFrog(to: cand.id) }
                                    }
                                }
                            }
                        }
                        if main.isEmpty && remaining.isEmpty {
                            Text(l.t("planning.noSwapOptions"))
                        }
                    }
                    .controlSize(.small)

                    Button(l.t("planning.drop")) {
                        mutateDraft(activeDraft) { $0.removeFromPlan(frog.id) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Menu(l.t("planning.pickFrog")) {
                        if !main.isEmpty {
                            Section(l.t("planning.swapFromMain")) {
                                ForEach(main) { cand in
                                    Button(swapMenuLabel(cand, board: board)) {
                                        mutateDraft(activeDraft) { $0.swapFrog(to: cand.id) }
                                    }
                                }
                            }
                        }
                        if !remaining.isEmpty {
                            Section(l.t("planning.swapFromRemaining")) {
                                ForEach(remaining) { cand in
                                    Button(swapMenuLabel(cand, board: board)) {
                                        mutateDraft(activeDraft) { $0.swapFrog(to: cand.id) }
                                    }
                                }
                            }
                        }
                    }
                    .controlSize(.small)
                    .disabled(main.isEmpty && remaining.isEmpty)
                }
            }

            if let frog, let task = board.byId[frog.id] {
                HStack(spacing: 8) {
                    AbcdeBadge(abcde: task.abcde, rank: task.abcdeRank)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(task.title)
                            .font(.body.weight(.semibold))
                            .lineLimit(2)
                            .contentShape(Rectangle())
                            .onTapGesture { ui.open(task) }
                        HStack(spacing: 6) {
                            Chip(text: frog.reason.shortLabel(language: l.language), color: reasonColor(frog.reason))
                            if frog.dueOnWeekend && frog.reason != .dueWeekend {
                                Chip(text: l.t("planning.dueWeekendTag"), color: Theme.orange)
                            }
                            GoalDot(goal: board.goal(task))
                            if let due = task.dueDate {
                                DueLabel(due: due, urgent: board.a(task)?.urgent == true)
                            }
                        }
                    }
                    Spacer()
                    estimateLabel((frog.estimatedMin, frog.usedDefaultEstimate))
                }
            } else {
                Text(l.t("planning.noFrog"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(Theme.frog.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.frog.opacity(0.3)))
    }

    private func mainTaskRow(
        item: DailyPlanItem,
        task: TaskItem,
        remaining: [DailyPlanItem],
        board: Board,
        activeDraft: DailyPlanDraft
    ) -> some View {
        HStack(spacing: 8) {
            AbcdeBadge(abcde: task.abcde, rank: task.abcdeRank)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .lineLimit(2)
                    .contentShape(Rectangle())
                    .onTapGesture { ui.open(task) }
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
            Spacer(minLength: 8)
            estimateLabel((item.estimatedMin, item.usedDefaultEstimate))
            Menu(l.t("planning.swap")) {
                Button("🐸 " + l.t("planning.makeFrog")) {
                    mutateDraft(activeDraft) { $0.swapFrog(to: item.id) }
                }
                if !remaining.isEmpty {
                    Divider()
                    Section(l.t("planning.swapWith")) {
                        ForEach(remaining) { cand in
                            Button(swapMenuLabel(cand, board: board)) {
                                mutateDraft(activeDraft) { $0.swapMain(item.id, with: cand.id) }
                            }
                        }
                    }
                }
            }
            .controlSize(.small)

            Button(l.t("planning.drop")) {
                mutateDraft(activeDraft) { $0.removeFromPlan(item.id) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Remaining / Backlog Pool

    private func remainingCard(items: [DailyPlanItem], board: Board, activeDraft: DailyPlanDraft, nextWork: String) -> some View {
        Card {
            DisclosureGroup(isExpanded: $showRemaining) {
                if items.isEmpty {
                    EmptyHint(text: "—")
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(items) { item in
                            if let task = board.byId[item.id] {
                                remainingRow(item: item, task: task, board: board, activeDraft: activeDraft, nextWork: nextWork)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
            } label: {
                SectionTitle(text: l.t("planning.remainingTitle", ["n": items.count]))
            }
        }
    }

    private func remainingRow(item: DailyPlanItem, task: TaskItem, board: Board, activeDraft: DailyPlanDraft, nextWork: String) -> some View {
        let choice = activeDraft.carryoverChoices[item.id]
        return HStack(spacing: 8) {
            AbcdeBadge(abcde: task.abcde, rank: task.abcdeRank)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .lineLimit(1)
                    .contentShape(Rectangle())
                    .onTapGesture { ui.open(task) }
                HStack(spacing: 6) {
                    Chip(text: item.reason.shortLabel(language: l.language), color: reasonColor(item.reason))
                    if item.overCapacity {
                        Chip(text: l.t("planning.overCapacityTag"), color: Theme.orange)
                    }
                    if item.dueOnWeekend && item.reason != .dueWeekend {
                        Chip(text: l.t("planning.dueWeekendTag"), color: Theme.orange)
                    }
                    if let choice {
                        switch choice {
                        case .nextWorkday:
                            Chip(text: l.t("planning.movedTo", ["date": Fmt.ymdShort(nextWork, language: l.language)]), color: .blue)
                        case .otherDate(let d):
                            Chip(text: l.t("planning.movedTo", ["date": Fmt.ymdShort(d, language: l.language)]), color: .blue)
                        case .backlog:
                            Chip(text: l.t("planning.toBacklog"), color: .secondary)
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            estimateLabel((item.estimatedMin, item.usedDefaultEstimate))
            Button {
                mutateDraft(activeDraft) { $0.swapFrog(to: item.id) }
            } label: {
                Text("🐸")
            }
            .buttonStyle(.borderless)
            .help(l.t("planning.makeFrog"))

            Button {
                mutateDraft(activeDraft) { $0.addToPlan(item.id) }
            } label: {
                Image(systemName: "plus.circle.fill")
            }
            .buttonStyle(.borderless)
            .help(l.t("planning.add"))
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
    }

    // MARK: - Helpers

    private func mutateDraft(_ base: DailyPlanDraft, _ edit: (inout DailyPlanDraft) -> Void) {
        var next = base
        edit(&next)
        draft = next
        committedBanner = nil
    }

    private func estimateLabel(_ est: (minutes: Int, isDefault: Bool)) -> some View {
        Text((est.isDefault ? "~" : "") + Fmt.minutes(est.minutes))
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }

    private func swapMenuLabel(_ item: DailyPlanItem, board: Board) -> String {
        let title = board.byId[item.id]?.title ?? item.task.title
        let est = (item.usedDefaultEstimate ? "~" : "") + Fmt.minutes(item.estimatedMin)
        let prefix = item.task.abcde.map { "[\($0.rawValue)] " } ?? ""
        return "\(prefix)\(title) (\(est))"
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

    private func capitalizeFirst(_ s: String) -> String {
        guard let first = s.first else { return s }
        return String(first).uppercased() + s.dropFirst()
    }
}
