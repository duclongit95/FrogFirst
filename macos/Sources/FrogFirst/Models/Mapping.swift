import Foundation
import FrogCore

// Conversions between SwiftData records and the backup structs (FrogCore).

extension GoalItem {
    convenience init(_ b: BGoal) {
        self.init(uid: b.id, title: b.title)
        details = b.description; horizon = b.horizon; keyArea = b.keyArea; priority = b.priority
        deadline = b.deadline; color = b.color; status = b.status; sample = b.sample; createdAt = b.createdAt ?? Date()
    }
    var backup: BGoal {
        var b = BGoal(id: uid, title: title)
        b.description = details; b.horizon = horizon; b.keyArea = keyArea; b.priority = priority; b.deadline = deadline
        b.color = color; b.status = status; b.sample = sample; b.createdAt = createdAt
        return b
    }
    var pgoal: PGoal { PGoal(id: uid, priority: priority) }
}

extension TaskItem {
    convenience init(_ b: BTask) {
        self.init(uid: b.id, title: b.title)
        details = b.description; goalId = b.goal; keyArea = b.keyArea; parentId = b.parent; abcde = b.abcde
        abcdeRank = b.abcdeRank; consequence = b.consequence; impact = b.impact; effort = b.effort; quadrant = b.quadrant
        dueDate = b.dueDate; plannedDate = b.plannedDate; blockStart = b.blockStart; blockEnd = b.blockEnd
        estimateMin = b.estimateMin; status = b.status; completedAt = b.completedAt; frogDate = b.frogDate; order = b.order
        tags = b.tags; pomodoros = b.pomodoros; workdir = b.workdir; sample = b.sample
        createdAt = b.createdAt ?? Date(); updatedAt = createdAt; projectId = b.project
    }
    var backup: BTask {
        var b = BTask(id: uid, title: title)
        b.description = details; b.goal = goalId; b.keyArea = keyArea; b.parent = parentId; b.abcde = abcde
        b.abcdeRank = abcdeRank; b.consequence = consequence; b.impact = impact; b.effort = effort; b.quadrant = quadrant
        b.dueDate = dueDate; b.plannedDate = plannedDate; b.blockStart = blockStart; b.blockEnd = blockEnd
        b.estimateMin = estimateMin; b.status = status; b.completedAt = completedAt; b.frogDate = frogDate; b.order = order
        b.tags = tags; b.pomodoros = pomodoros; b.workdir = workdir; b.sample = sample; b.createdAt = createdAt
        b.project = projectId
        return b
    }
}

extension TimeLogItem {
    convenience init(_ b: BLog) {
        self.init(uid: b.id, taskId: b.task, start: b.start)
        end = b.end; kind = b.kind; pomodoroCompleted = b.pomodoroCompleted; interruptions = b.interruptions; note = b.note
    }
    var backup: BLog {
        var b = BLog(id: uid, start: start)
        b.task = taskId; b.end = end; b.kind = kind; b.pomodoroCompleted = pomodoroCompleted; b.interruptions = interruptions; b.note = note
        return b
    }
    var rlog: RLog { RLog(task: taskId, start: start, end: end, kind: kind, pomodoroCompleted: pomodoroCompleted, interruptions: interruptions) }
}

extension AgentRunItem {
    convenience init(_ b: BRun) {
        self.init(uid: b.id, taskId: b.task, agentId: b.agentId)
        agentName = b.agentName; mode = b.mode; allowWrite = b.allowWrite; workdir = b.workdir; prompt = b.prompt
        status = b.status; output = b.output; hint = b.hint; error = b.error; startedAt = b.startedAt; endedAt = b.endedAt
        createdAt = b.createdAt ?? b.startedAt ?? Date()
        projectId = b.project; promptId = b.promptId
    }
    var backup: BRun {
        var b = BRun(id: uid, agentId: agentId)
        b.task = taskId; b.agentName = agentName; b.mode = mode; b.allowWrite = allowWrite; b.workdir = workdir; b.prompt = prompt
        b.status = status; b.output = output; b.hint = hint; b.error = error; b.startedAt = startedAt; b.endedAt = endedAt
        b.createdAt = createdAt
        b.project = projectId; b.promptId = promptId
        return b
    }
}

extension IdeaItem {
    convenience init(_ b: BIdea) {
        self.init(uid: b.id, title: b.title)
        pitch = b.pitch; fit = b.fit; revenueModel = b.revenueModel; potential = b.potential; effort = b.effort
        hoursPerWeek = b.hoursPerWeek; timeToFirstRevenue = b.timeToFirstRevenue; startupCost = b.startupCost
        anonymity = b.anonymity; firstSteps = b.firstSteps; risks = b.risks; status = b.status; goalId = b.goal
        agent = b.agent; createdAt = b.createdAt ?? Date()
    }
    var backup: BIdea {
        var b = BIdea(id: uid, title: title)
        b.pitch = pitch; b.fit = fit; b.revenueModel = revenueModel; b.potential = potential; b.effort = effort
        b.hoursPerWeek = hoursPerWeek; b.timeToFirstRevenue = timeToFirstRevenue; b.startupCost = startupCost
        b.anonymity = anonymity; b.firstSteps = firstSteps; b.risks = risks; b.status = status; b.goal = goalId
        b.agent = agent; b.createdAt = createdAt
        return b
    }
}

extension ProjectItem {
    convenience init(_ b: BProject) {
        self.init(uid: b.id, name: b.name)
        details = b.description; folder = b.folder; status = b.status; color = b.color; icon = b.icon; notes = b.notes
        risk = b.risk; links = b.links; attachments = b.attachments; goalId = b.goal; contextSummary = b.contextSummary
        createdAt = b.createdAt ?? Date(); updatedAt = createdAt; lastActivityAt = createdAt
    }
    var backup: BProject {
        var b = BProject(id: uid, name: name)
        b.description = details; b.folder = folder; b.status = status; b.color = color; b.icon = icon; b.notes = notes
        b.risk = risk; b.links = links; b.attachments = attachments; b.goal = goalId; b.contextSummary = contextSummary
        b.createdAt = createdAt
        return b
    }
}

extension MilestoneItem {
    convenience init(_ b: BMilestone) {
        self.init(uid: b.id, projectId: b.project, title: b.title)
        due = b.due; done = b.done; order = b.order
    }
    var backup: BMilestone { var b = BMilestone(id: uid, project: projectId, title: title); b.due = due; b.done = done; b.order = order; return b }
}

extension PromptItem {
    convenience init(_ b: BPrompt) {
        self.init(uid: b.id, projectId: b.project, title: b.title)
        request = b.request; target = b.target; prompt = b.prompt; agent = b.agent; status = b.status; criteria = b.criteria
        assumptions = b.assumptions; questions = b.questions; version = b.version; parentId = b.parent; isTemplate = b.isTemplate
        createdAt = b.createdAt ?? Date(); updatedAt = createdAt
    }
    var backup: BPrompt {
        var b = BPrompt(id: uid, project: projectId, title: title)
        b.request = request; b.target = target; b.prompt = prompt; b.agent = agent; b.status = status; b.criteria = criteria
        b.assumptions = assumptions; b.questions = questions; b.version = version; b.parent = parentId; b.isTemplate = isTemplate
        b.createdAt = createdAt
        return b
    }
}

extension ProjectLogItem {
    convenience init(_ b: BProjectLog) {
        self.init(uid: b.id, projectId: b.project)
        kind = b.kind; title = b.title; body = b.body; runId = b.run; createdAt = b.createdAt ?? Date()
    }
    var backup: BProjectLog {
        var b = BProjectLog(id: uid, project: projectId); b.kind = kind; b.title = title; b.body = body; b.run = runId; b.createdAt = createdAt
        return b
    }
}
