import Foundation
import Observation
import FrogCore

/// Window-level UI state shared by pages (selected task drawer, Frog Mode, new-task sheet).
@MainActor @Observable
final class UIState {
    var page: Page? = .today
    var inspected: String? // task uid shown in the inspector
    var frogMode: String? // task uid in Frog Mode
    var newTask: NewTaskRequest?
    var showShortcuts = false
    var delegateTask: String? // task uid for the "Giao cho AI" sheet
    var viewRun: String? // AgentRun uid shown in the run viewer
    var assist: AssistRequest?

    func open(_ t: TaskItem) { inspected = t.uid }
}

struct NewTaskRequest: Identifiable {
    let id = UUID()
    var goalId: String?
    var plannedDate: String?
}

struct AssistRequest: Identifiable {
    let id = UUID()
    var taskId: String
    var agent: AgentId
}
