import Foundation
import Observation
import SwiftData
import FrogCore

/// 💡 money-making project ideas: one generation at a time, results stored as IdeaItem.
@MainActor @Observable
final class IdeasController {
    private(set) var running = false
    private(set) var agent: AgentId = .claude
    private(set) var startedAt = Date()
    private(set) var error = ""
    private(set) var hint = ""
    private(set) var raw = ""
    private(set) var lastCount = 0
    @ObservationIgnored private var key = ""
    @ObservationIgnored private let store: AppStore
    @ObservationIgnored private let ai: AIRunner

    init(store: AppStore, ai: AIRunner) { self.store = store; self.ai = ai }

    func generate(agent: AgentId, focus: String, count: Int) {
        guard !running else { return }
        let s = store.settings
        let goals = store.all(GoalItem.self)
        let ideas = store.all(IdeaItem.self)
        var input = AIPlanLogic.IdeaInput()
        input.profile = s.ideaProfile; input.focus = focus; input.language = s.language; input.keyAreas = s.keyAreas
        input.activeGoals = goals.filter { $0.status == "active" }.map { (title: $0.title, horizon: $0.horizon) }
        input.achievedGoals = goals.filter { $0.status == "achieved" }.map(\.title)
        input.doneTitles = store.all(TaskItem.self).filter { $0.status == .done }
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }.prefix(60).map(\.title)
        input.avoid = ideas.map(\.title)
        input.count = count
        input.computerOnly = s.ideaComputerOnly; input.anonymous = s.ideaAnonymous; input.capital = s.ideaCapital
        let prompt = AIPlanLogic.ideasPrompt(input)
        let avoid = input.avoid
        running = true; self.agent = agent; startedAt = Date(); error = ""; hint = ""; raw = ""
        key = UUID().uuidString
        let k = key
        Task {
            let r = await ai.think(agentId: agent, prompt: prompt, model: agent == .claude ? s.aiPlanModel : nil, timeout: 15 * 60, key: k)
            guard k == key else { return }
            running = false; raw = r.output
            guard r.ok else { error = r.error; hint = r.hint; return }
            do {
                let list = AIPlanLogic.normalizeIdeas(try AIPlanLogic.extractJSON(r.output), max: count, avoid: avoid)
                for b in list {
                    let i = IdeaItem(b); i.agent = agent.rawValue; i.createdAt = Date()
                    store.context.insert(i)
                }
                lastCount = list.count
                store.save()
                store.revision += 1
                if list.isEmpty { error = "No new ideas in the answer." }
            } catch { self.error = error.localizedDescription }
        }
    }

    func cancel() { ai.cancelThink(key); key = ""; running = false }

    /// Idea → quarter goal (KRA = ideaKeyArea) + B tasks from the first steps.
    @discardableResult
    func convert(_ idea: IdeaItem) -> GoalItem {
        let s = store.settings
        let g = store.newGoal(title: idea.title)
        g.details = [idea.pitch, idea.revenueModel.isEmpty ? "" : "💰 " + idea.revenueModel,
                     idea.anonymity.isEmpty ? "" : "🕶 " + idea.anonymity].filter { !$0.isEmpty }.joined(separator: "\n")
        g.horizon = "quarter"; g.priority = 2; g.keyArea = s.ideaKeyArea; g.color = "#F59E0B"
        g.deadline = Calendar.current.date(byAdding: .day, value: 90, to: Date())
        if !s.ideaKeyArea.isEmpty && !s.keyAreas.contains(s.ideaKeyArea) { store.settings.keyAreas.append(s.ideaKeyArea) }
        for (i, step) in idea.firstSteps.enumerated() {
            let t = store.newTask(title: step, goalId: g.uid, abcde: .B, estimateMin: 50)
            t.abcdeRank = i + 1
        }
        idea.status = "converted"
        idea.goalId = g.uid
        store.save()
        store.revision += 1
        return g
    }
}
