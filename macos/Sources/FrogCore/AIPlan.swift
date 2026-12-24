import Foundation

// Pure helpers for the AI day review & plan, ✨ single-task assist and 💡 ideas:
// context with short keys (T1…, G1…), prompts, JSON extraction and normalisation. No I/O.

// MARK: - plan model (stored as JSON)

public struct PlanFrog: Codable, Equatable, Sendable { public var task: String; public var reason: String }
public struct PlanBlock: Codable, Equatable, Sendable {
    public var task: String; public var start: String; public var end: String
    public var pomodoros: Int; public var abcde: String?; public var rank: Int?; public var reason: String
    public var autoAdded = false
}
public struct PlanItemReason: Codable, Equatable, Sendable { public var task: String; public var reason: String; public var agent: String? }
public struct PlanGoalReview: Codable, Equatable, Sendable { public var goal: String; public var status: String; public var comment: String }
public struct PlanNewTask: Codable, Equatable, Sendable {
    public var title: String; public var goal: String?; public var abcde: String; public var estimateMin: Int; public var reason: String
}

public struct DayPlan: Codable, Equatable, Sendable {
    public var summary = ""
    public var frog: PlanFrog?
    public var schedule: [PlanBlock] = []
    public var delegate: [PlanItemReason] = []
    public var deferred: [PlanItemReason] = []
    public var eliminate: [PlanItemReason] = []
    public var goals: [PlanGoalReview] = []
    public var newTasks: [PlanNewTask] = []
    public var risks: [String] = []
    public var tips: [String] = []
    public var totalMinutes = 0
    public init() {}
}

// MARK: - input

public struct PlanTaskInput: Sendable {
    public var id: String, title: String
    public var goal: String?
    public var abcde: Abcde?, rank: Int?
    public var impact: Int, effort: Int, value: Double, top20: Bool, urgent: Bool
    public var due: Date?
    public var quadrant: Quadrant
    public var estimateMin: Int?
    public var status: TaskStatus
    public var plannedDate: String?
    public var consequence: String, description: String
    public var subtasks: Int, pomodoros: Int
    public var project: String? // project name, if any
    public init(id: String, title: String, goal: String? = nil, abcde: Abcde? = nil, rank: Int? = nil, impact: Int = 5, effort: Int = 5,
                value: Double = 1, top20: Bool = false, urgent: Bool = false, due: Date? = nil, quadrant: Quadrant = .Q4,
                estimateMin: Int? = nil, status: TaskStatus = .todo, plannedDate: String? = nil, consequence: String = "",
                description: String = "", subtasks: Int = 0, pomodoros: Int = 0) {
        self.id = id; self.title = title; self.goal = goal; self.abcde = abcde; self.rank = rank; self.impact = impact
        self.effort = effort; self.value = value; self.top20 = top20; self.urgent = urgent; self.due = due; self.quadrant = quadrant
        self.estimateMin = estimateMin; self.status = status; self.plannedDate = plannedDate; self.consequence = consequence
        self.description = description; self.subtasks = subtasks; self.pomodoros = pomodoros
    }
}

public struct PlanGoalInput: Sendable {
    public var id: String, title: String, horizon: String, priority: Int, keyArea: String
    public var deadline: Date?
    public var status: String
    public var progressPct: Int?
    public init(id: String, title: String, horizon: String = "quarter", priority: Int = 2, keyArea: String = "", deadline: Date? = nil,
                status: String = "active", progressPct: Int? = nil) {
        self.id = id; self.title = title; self.horizon = horizon; self.priority = priority; self.keyArea = keyArea
        self.deadline = deadline; self.status = status; self.progressPct = progressPct
    }
}

/// Short-key maps so database ids never leak into prompts.
public struct PlanKeys: Codable, Equatable, Sendable {
    public var taskById: [String: String] = [:] // T1 -> id
    public var goalById: [String: String] = [:] // G1 -> id
    public var taskKey: [String: String] = [:] // id -> T1
    public var goalKey: [String: String] = [:] // id -> G1
    public init() {}
}

public enum AIPlanLogic {
    public static let maxTasks = 80

    static func s(_ v: String, _ max: Int) -> String { String(v.trimmingCharacters(in: .whitespacesAndNewlines).prefix(max)) }

    /// Builds the JSON payload for the planner and the key maps.
    public static func context(date: String, tasks: [PlanTaskInput], goals: [PlanGoalInput], settings: BSettings,
                               doneRecent: [(title: String, at: Date?)] = [], yesterdayFrog: (title: String, eaten: Bool)? = nil,
                               note: String = "", now: Date = Date()) -> (payload: [String: Any], keys: PlanKeys) {
        let dayStart = Day.parse(date) ?? now
        func overdue(_ t: PlanTaskInput) -> Bool { (t.due.map { $0 < dayStart }) ?? false }
        func pri(_ t: PlanTaskInput) -> Int { overdue(t) ? 0 : (t.urgent ? 1 : 2) }
        let sorted = stableSorted(tasks.filter { $0.status.isOpen }) { a, b in
            if pri(a) != pri(b) { return pri(a) < pri(b) }
            let la = a.abcde?.index ?? 99, lb = b.abcde?.index ?? 99
            if la != lb { return la < lb }
            let ra = a.rank ?? Int.max, rb = b.rank ?? Int.max
            if ra != rb { return ra < rb }
            return a.value > b.value
        }.prefix(maxTasks)
        var keys = PlanKeys()
        let active = goals.filter { $0.status == "active" }
        for (i, g) in active.enumerated() { keys.goalKey[g.id] = "G\(i + 1)"; keys.goalById["G\(i + 1)"] = g.id }
        for (i, t) in sorted.enumerated() { keys.taskKey[t.id] = "T\(i + 1)"; keys.taskById["T\(i + 1)"] = t.id }

        func compact(_ d: [String: Any?]) -> [String: Any] { d.compactMapValues { $0 } }
        let payload: [String: Any] = compact([
            "date": date,
            "now": J.iso.string(from: now),
            "workdayStart": settings.workdayStart,
            "capacityMin": settings.aiPlanCapacityMin,
            "pomodoro": ["workMin": settings.pomodoroWork, "shortBreakMin": settings.pomodoroShortBreak,
                         "longBreakMin": settings.pomodoroLongBreak, "longEvery": settings.pomodoroLongEvery],
            "yesterdayFrog": yesterdayFrog.map { ["title": $0.title, "eaten": $0.eaten] as [String: Any] },
            "goals": active.map { g in compact([
                "key": keys.goalKey[g.id], "title": g.title, "horizon": g.horizon, "priority": g.priority,
                "keyArea": g.keyArea.isEmpty ? nil : g.keyArea, "deadline": g.deadline.map { Day.ymd($0) }, "progressPct": g.progressPct,
            ]) },
            "tasks": sorted.map { t in compact([
                "key": keys.taskKey[t.id], "title": t.title, "goal": t.goal.flatMap { keys.goalKey[$0] },
                "abcde": t.abcde?.rawValue, "rank": t.rank, "impact": t.impact, "effort": t.effort, "value": t.value,
                "top20": t.top20 ? true : nil, "due": t.due.map { Day.ymd($0) }, "overdue": overdue(t) ? true : nil,
                "urgent": t.urgent ? true : nil, "quadrant": t.quadrant.rawValue, "estimateMin": t.estimateMin, "status": t.status.rawValue,
                "plannedDate": t.plannedDate, "consequence": t.consequence.isEmpty ? nil : s(t.consequence, 160),
                "description": t.description.isEmpty ? nil : s(t.description, 200),
                "subtasks": t.subtasks > 0 ? t.subtasks : nil, "pomodorosDone": t.pomodoros > 0 ? t.pomodoros : nil,
                "project": t.project,
            ]) },
            "doneLast7Days": doneRecent.prefix(40).map { compact(["title": $0.title, "doneAt": $0.at.map { Day.ymd($0) }]) },
            "note": note.isEmpty ? nil : s(note, 1000),
        ])
        return (payload, keys)
    }

    static let schema = """
    { "summary": "", "frog": {"task":"T1","reason":""},
      "schedule": [{"task":"T1","start":"08:30","end":"10:25","pomodoros":4,"abcde":"A","rank":1,"reason":""}],
      "delegate": [{"task":"T5","agent":"claude|agy|devin|antigravity","reason":""}],
      "defer": [{"task":"T7","reason":""}], "eliminate": [{"task":"T9","reason":""}],
      "goals": [{"goal":"G1","status":"on_track|at_risk|stalled","comment":""}],
      "newTasks": [{"title":"","goal":"G1","abcde":"B","estimateMin":50,"reason":""}],
      "risks": [""], "tips": [""] }
    """

    static func json(_ v: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys, .withoutEscapingSlashes]) else { return "{}" }
        return String(decoding: d, as: UTF8.self)
    }

    static func langName(_ code: String) -> String { code == "en" ? "English" : "Vietnamese" }

    public static func prompt(payload: [String: Any], language: String, feedback: String = "", previous: [String: Any]? = nil) -> String {
        var p = [
            "You are an expert personal productivity coach using Brian Tracy's methods. Review my tasks and plan my day.",
            "",
            "Rules to apply:",
            "- Eat That Frog: pick ONE frog – the most important, usually hardest A task with the biggest consequence – and schedule it FIRST, at the start of the workday.",
            "- ABCDE: A = must (serious consequences), B = should, C = nice, D = delegate, E = eliminate. Never start a B while an A is undone. Rank inside a letter (A1, A2…).",
            "- 80/20: favour top20 / high-value tasks and tasks that move goals forward; do not fill the day with low-value work.",
            "- Eisenhower: Q1 do now, Q2 schedule (protect it), Q3 delegate (suggest an AI agent), Q4 eliminate.",
            "- Pomodoro: time blocks are multiples of pomodoros (work + short break, long break every N); a 25-min pomodoro needs ~30 min with its break.",
            "- Respect capacityMin (total scheduled minutes must not exceed it), start at workdayStart, leave buffers, no overlapping blocks.",
            "- Overdue and urgent tasks must be scheduled, deferred with a reason, or delegated – never silently ignored.",
            "- Only use task keys (T1…) and goal keys (G1…) that exist in the data. Each task appears at most once in schedule.",
            "- In human-readable text never mention the keys (T1, G2…): refer to tasks and goals by their title.",
            "- Write every human-readable text (summary, reasons, comments, risks, tips, newTasks titles) in \(langName(language)). Be concise.",
            "- Do not read or change any files and do not run commands.",
            "",
            "Reply with ONLY one JSON object, no prose before or after, following exactly this schema:",
            schema,
            "",
            "Data:",
            "```json",
            json(payload),
            "```",
        ]
        if let previous {
            p += ["", "This is my previous plan for the same day (same keys). I want a SUBSTANTIALLY DIFFERENT alternative – a different frog or a clearly different schedule/strategy – taking my feedback into account:",
                  "```json", json(previous), "```"]
        }
        let fb = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        if !fb.isEmpty { p += ["", "My feedback: \(fb.prefix(1500))"] }
        return p.joined(separator: "\n")
    }

    public enum ExtractError: Error, Equatable, LocalizedError {
        case notFound, invalid(String)
        public var errorDescription: String? {
            switch self {
            case .notFound: return "No JSON object found in the output"
            case .invalid(let m): return "Invalid JSON in the output: \(m)"
            }
        }
    }

    /// Prefer a ```json fenced block, else first "{" .. last "}".
    public static func extractJSON(_ text: String) throws -> [String: Any] {
        let re = try! NSRegularExpression(pattern: "```(?:json)?\\s*([\\s\\S]*?)```", options: [.caseInsensitive])
        let ns = text as NSString
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let body = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if body.hasPrefix("{"), let obj = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any] { return obj }
        }
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b else { throw ExtractError.notFound }
        do {
            guard let obj = try JSONSerialization.jsonObject(with: Data(text[a...b].utf8)) as? [String: Any] else { throw ExtractError.notFound }
            return obj
        } catch let e as ExtractError { throw e } catch { throw ExtractError.invalid(error.localizedDescription) }
    }

    /// "9:5", "09:05:00", 905 → "09:05" (or nil).
    public static func normHm(_ v: Any?) -> String? {
        var str: String
        if let n = J.num(v), !(v is String) { let i = Int(n); guard i >= 0 && i < 2400 else { return nil }; str = "\(i / 100):\(i % 100)" }
        else if let s = v as? String { str = s } else { return nil }
        str = str.trimmingCharacters(in: .whitespaces)
        let re = try! NSRegularExpression(pattern: "^(\\d{1,2})[:h.](\\d{1,2})")
        let ns = str as NSString
        guard let m = re.firstMatch(in: str, range: NSRange(location: 0, length: ns.length)),
              let h = Int(ns.substring(with: m.range(at: 1))), let mi = Int(ns.substring(with: m.range(at: 2))),
              h <= 23, mi <= 59 else { return nil }
        return String(format: "%02d:%02d", h, mi)
    }

    static func toMin(_ hm: String) -> Int { HM.toMin(hm) ?? 0 }
    static func toHm(_ m: Int) -> String { String(format: "%02d:%02d", (m / 60) % 24, m % 60) }
    static func clampInt(_ v: Any?, _ lo: Int, _ hi: Int, _ dflt: Int?) -> Int? {
        guard let n = J.num(v) else { return dflt }
        return min(hi, max(lo, Int(n.rounded())))
    }
    static func str(_ v: Any?, _ max: Int = 400) -> String { (v as? String).map { s($0, max) } ?? "" }
    static func arr(_ v: Any?, _ max: Int) -> [Any] { Array(((v as? [Any]) ?? []).prefix(max)) }
    static func letter(_ v: Any?) -> String? {
        guard let x = (v as? String)?.uppercased(), Abcde(rawValue: x) != nil else { return nil }
        return x
    }

    /// Turns the model's JSON into a safe plan with real ids.
    public static func normalize(_ raw: [String: Any], keys: PlanKeys, tasks: [String: PlanTaskInput],
                                 workdayStart: String, pomodoroWork: Int) -> DayPlan {
        func tid(_ v: Any?) -> String? { (v as? String).flatMap { keys.taskById[$0.trimmingCharacters(in: .whitespaces).uppercased()] } }
        func gid(_ v: Any?) -> String? { (v as? String).flatMap { keys.goalById[$0.trimmingCharacters(in: .whitespaces).uppercased()] } }
        var plan = DayPlan()
        plan.summary = str(raw["summary"], 1500)
        if let f = raw["frog"] as? [String: Any], let id = tid(f["task"]) { plan.frog = PlanFrog(task: id, reason: str(f["reason"])) }

        var seen = Set<String>()
        var schedule: [PlanBlock] = []
        for case let it as [String: Any] in arr(raw["schedule"], 40) {
            guard let id = tid(it["task"]), !seen.contains(id), let start = normHm(it["start"]) else { continue }
            let t = tasks[id]
            var end = normHm(it["end"])
            if end == nil || toMin(end!) <= toMin(start) {
                end = toHm(toMin(start) + max(15, t?.estimateMin ?? pomodoroWork * 2))
            }
            seen.insert(id)
            let dur = toMin(end!) - toMin(start)
            schedule.append(PlanBlock(
                task: id, start: start, end: end!,
                pomodoros: clampInt(it["pomodoros"], 0, 16, max(1, Int((Double(dur) / Double(pomodoroWork + 5)).rounded())))!,
                abcde: letter(it["abcde"]) ?? t?.abcde?.rawValue,
                rank: it["rank"] == nil || it["rank"] is NSNull ? nil : clampInt(it["rank"], 1, 99, nil),
                reason: str(it["reason"], 300)))
        }
        if let frog = plan.frog, !seen.contains(frog.task) {
            let t = tasks[frog.task]
            let startMin = toMin(normHm(workdayStart) ?? "08:30")
            let dur = max(25, t?.estimateMin ?? pomodoroWork * 2)
            schedule.append(PlanBlock(task: frog.task, start: toHm(startMin), end: toHm(startMin + dur),
                                      pomodoros: max(1, Int((Double(dur) / Double(pomodoroWork + 5)).rounded())),
                                      abcde: t?.abcde?.rawValue ?? "A", rank: 1, reason: frog.reason, autoAdded: true))
        }
        plan.schedule = stableSorted(schedule) { toMin($0.start) < toMin($1.start) }

        func list(_ key: String, agent: Bool = false) -> [PlanItemReason] {
            var out: [PlanItemReason] = []; var s = Set<String>()
            for case let it as [String: Any] in arr(raw[key], 40) {
                guard let id = tid(it["task"]), !s.contains(id) else { continue }
                s.insert(id)
                var a: String? = nil
                if agent, let x = (it["agent"] as? String)?.lowercased(), AgentId(rawValue: x) != nil { a = x }
                out.append(PlanItemReason(task: id, reason: str(it["reason"], 300), agent: a))
            }
            return out
        }
        plan.delegate = list("delegate", agent: true)
        plan.deferred = list("defer")
        plan.eliminate = list("eliminate")
        for case let g as [String: Any] in arr(raw["goals"], 30) {
            guard let id = gid(g["goal"]), !plan.goals.contains(where: { $0.goal == id }) else { continue }
            let st = (g["status"] as? String).flatMap { ["on_track", "at_risk", "stalled"].contains($0) ? $0 : nil } ?? "on_track"
            plan.goals.append(PlanGoalReview(goal: id, status: st, comment: str(g["comment"], 300)))
        }
        for case let n as [String: Any] in arr(raw["newTasks"], 10) {
            let title = str(n["title"], 200)
            guard !title.isEmpty else { continue }
            plan.newTasks.append(PlanNewTask(title: title, goal: gid(n["goal"]), abcde: letter(n["abcde"]) ?? "B",
                                             estimateMin: clampInt(n["estimateMin"], 5, 480, 50)!, reason: str(n["reason"], 300)))
        }
        plan.risks = arr(raw["risks"], 10).map { str($0, 300) }.filter { !$0.isEmpty }
        plan.tips = arr(raw["tips"], 10).map { str($0, 300) }.filter { !$0.isEmpty }
        plan.totalMinutes = plan.schedule.reduce(0) { $0 + toMin($1.end) - toMin($1.start) }
        return plan
    }

    /// The plan back in short keys (for "make a different plan" prompts).
    public static func toKeys(_ plan: DayPlan, keys: PlanKeys) -> [String: Any] {
        let tk = { (id: String) in keys.taskKey[id] }
        var out: [String: Any] = ["summary": plan.summary]
        if let f = plan.frog, let k = tk(f.task) { out["frog"] = ["task": k, "reason": f.reason] }
        out["schedule"] = plan.schedule.compactMap { s in tk(s.task).map { ["task": $0, "start": s.start, "end": s.end, "pomodoros": s.pomodoros] } }
        out["delegate"] = plan.delegate.compactMap { d in tk(d.task).map { ["task": $0] } }
        out["defer"] = plan.deferred.compactMap { d in tk(d.task).map { ["task": $0] } }
        out["eliminate"] = plan.eliminate.compactMap { d in tk(d.task).map { ["task": $0] } }
        out["newTasks"] = plan.newTasks.map { ["title": $0.title, "abcde": $0.abcde] }
        return out
    }

    // MARK: - ✨ assist

    public struct Assist: Equatable, Sendable {
        public var abcde: Abcde?, impact: Int?, effort: Int?, estimateMin: Int?
        public var consequence: String, steps: [String], reasoning: String
    }

    public static func assistPrompt(title: String, description: String, goalTitle: String?, goalPriority: Int?, keyArea: String,
                                    due: Date?, abcde: Abcde?, impact: Int, effort: Int, estimateMin: Int?, consequence: String,
                                    existingSteps: [String], pomodoroMin: Int, language: String) -> String {
        var data: [String: Any] = [
            "title": title,
            "current": ["abcde": abcde?.rawValue ?? NSNull(), "impact": impact, "effort": effort,
                        "estimateMin": estimateMin ?? NSNull(), "consequence": consequence] as [String: Any],
            "existingSteps": existingSteps, "pomodoroMin": pomodoroMin,
        ]
        if !description.isEmpty { data["description"] = s(description, 1500) }
        if let goalTitle { data["goal"] = ["title": goalTitle, "priority": goalPriority ?? 2] as [String: Any] }
        if !keyArea.isEmpty { data["keyArea"] = keyArea }
        if let due { data["due"] = Day.ymd(due) }
        return [
            "You are a productivity coach (Brian Tracy: Eat That Frog, ABCDE, 80/20, salami slicing). Assess this single task.",
            "- abcde: A must (serious consequences) … E eliminate. impact & effort: integers 1–10. estimateMin: realistic total minutes.",
            "- consequence: one sentence – what happens if it is not done.",
            "- steps: 3–8 concrete next actions, each about one pomodoro (\(pomodoroMin) min), each starting with a verb. Do not repeat existing steps.",
            "- reasoning: 1–3 sentences. Write consequence, steps and reasoning in \(langName(language)).",
            "Do not read or change any other files and do not run commands. Reply with ONLY this JSON (no prose before or after):",
            #"{ "abcde": "A", "impact": 8, "effort": 5, "estimateMin": 120, "consequence": "", "steps": [""], "reasoning": "" }"#,
            "",
            "```json",
            json(data),
            "```",
        ].joined(separator: "\n")
    }

    public static func normalizeAssist(_ r: [String: Any]) -> Assist {
        Assist(abcde: letter(r["abcde"]).flatMap(Abcde.init(rawValue:)),
               impact: clampInt(r["impact"], 1, 10, nil), effort: clampInt(r["effort"], 1, 10, nil),
               estimateMin: clampInt(r["estimateMin"], 5, 2400, nil),
               consequence: str(r["consequence"], 400),
               steps: arr(r["steps"], 8).map { v in str((v as? [String: Any])?["title"] ?? v, 200) }.filter { !$0.isEmpty },
               reasoning: str(r["reasoning"], 800))
    }

    // MARK: - 💡 ideas

    static let ideaSchema = """
    { "ideas": [ {
      "title": "short name",
      "pitch": "1–2 sentences: what it is and who pays",
      "fit": "why it fits ME (my skills / time / goals)",
      "revenueModel": "how money comes in, with a realistic price point",
      "potential": "low|medium|high",
      "effort": "s|m|l",
      "hoursPerWeek": 5,
      "timeToFirstRevenue": "e.g. 4–6 weeks",
      "startupCost": "realistic amount to invest, e.g. ~0 / 5–20 million VND",
      "anonymity": "how to run it without revealing my identity (brand/pseudonym, platform, payments)",
      "firstSteps": ["verb-first step ~1–2 pomodoros", "…3–5 steps"],
      "risks": ["…"]
    } ] }
    """

    public struct IdeaInput: Sendable {
        public var profile = "", focus = "", language = "vi"
        public var keyAreas: [String] = []
        public var activeGoals: [(title: String, horizon: String)] = []
        public var achievedGoals: [String] = []
        public var doneTitles: [String] = []
        public var avoid: [String] = []
        public var count = 5
        public var computerOnly = true, anonymous = true
        public var capital = ""
        public init() {}
    }

    public static func ideasPrompt(_ p: IdeaInput) -> String {
        let n = min(10, max(1, p.count))
        var constraints: [String: Any] = ["computerOnly": p.computerOnly, "anonymous": p.anonymous]
        if !p.capital.isEmpty { constraints["capital"] = s(p.capital, 200) }
        var data: [String: Any] = [
            "keyResultAreas": Array(p.keyAreas.prefix(20)),
            "currentGoals": p.activeGoals.prefix(30).map { ["title": $0.title, "horizon": $0.horizon] },
            "achievedGoals": Array(p.achievedGoals.prefix(20)),
            "recentlyCompletedTasks": Array(p.doneTitles.prefix(60)),
            "alreadySuggested_doNotRepeat": Array(p.avoid.prefix(80)),
            "constraints": constraints,
        ]
        if !p.profile.isEmpty { data["profile"] = s(p.profile, 3000) }
        if !p.focus.isEmpty { data["focusForThisRound"] = s(p.focus, 500) }
        return [
            "I have free time and want to start a new side project to EARN MONEY. Suggest \(n) concrete, realistic project ideas for me.",
            "",
            "Rules:",
            p.computerOnly
                ? "- Cover the WHOLE range of money-making projects that can be done entirely on a computer / online (no physical stock handling, no on-site work, no meetings in person). They do not have to match my current skills – if new skills are needed, say what to learn. Still mention when my profile/goals give me an edge."
                : "- Base them on my profile, skills shown by my goals and completed tasks, and my key result areas. Prefer ideas that reuse what I already know.",
            p.capital.isEmpty
                ? "- Prefer low-cost ideas; state any capital needed."
                : "- I can invest extra capital: \(s(p.capital, 200)). Include ideas that need investment when the return justifies it, and state the amount.",
            p.anonymous
                ? "- I must NOT reveal my identity: no real name, face, voice or personal brand, no public profile tied to me. Every idea needs a concrete \"anonymity\" plan (pseudonymous brand, platform/marketplace, how payments are received). Anonymous to customers and the public only – it must stay legal, with proper registration and taxes."
                : "- Explain in \"anonymity\" whether the idea needs a public personal brand.",
            "- Each idea must be doable by one person part-time, legal and ethical (no scams, spam, gambling, piracy, fake reviews or misleading customers), with a clear paying customer and a realistic first-revenue path.",
            "- Mix quick wins (low cost, first revenue in weeks) and bigger bets. Be specific: name the niche, the offer and a price point.",
            "- Do not repeat or lightly reword anything in alreadySuggested_doNotRepeat, and do not duplicate my current goals.",
            "- firstSteps: 3–5 concrete next actions, each starting with a verb, small enough for 1–2 pomodoros.",
            "- Write all text in \(langName(p.language)). Be concise and honest about risks.",
            "- Do not read or change any other files and do not run commands. Reply with ONLY this JSON (no prose before or after):",
            ideaSchema,
            "",
            "```json",
            json(data),
            "```",
        ].joined(separator: "\n")
    }

    public static func normalizeIdeas(_ raw: Any, max: Int = 10, avoid: [String] = []) -> [BIdea] {
        let list = (raw as? [Any]) ?? arr((raw as? [String: Any])?["ideas"], 20)
        var seen = Set(avoid.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        var out: [BIdea] = []
        for case let it as [String: Any] in list {
            let title = str(it["title"], 140)
            guard !title.isEmpty, !seen.contains(title.lowercased()) else { continue }
            seen.insert(title.lowercased())
            var i = BIdea(id: Backup.newId(), title: title)
            i.pitch = str(it["pitch"], 600); i.fit = str(it["fit"], 600); i.revenueModel = str(it["revenueModel"], 600)
            let pot = str(it["potential"], 10).lowercased(); i.potential = ["low", "medium", "high"].contains(pot) ? pot : "medium"
            let eff = str(it["effort"], 3).lowercased(); i.effort = ["s", "m", "l"].contains(eff) ? eff : "m"
            i.hoursPerWeek = clampInt(it["hoursPerWeek"], 1, 60, nil)
            i.timeToFirstRevenue = str(it["timeToFirstRevenue"], 80)
            i.startupCost = str(it["startupCost"], 160)
            i.anonymity = str(it["anonymity"], 500)
            i.firstSteps = arr(it["firstSteps"], 6).map { v in str((v as? [String: Any])?["title"] ?? v, 200) }.filter { !$0.isEmpty }
            i.risks = arr(it["risks"], 5).map { str($0, 200) }.filter { !$0.isEmpty }
            out.append(i)
            if out.count >= max { break }
        }
        return out
    }
}
