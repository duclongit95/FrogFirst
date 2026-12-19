import Foundation
import Observation
import FrogCore

/// The one sheet shown at a time (several `.sheet` modifiers on one view can silently fail to present).
enum AppSheet: Identifiable {
    case newTask(NewTaskRequest)
    case delegate(String) // task uid
    case run(String) // AgentRun uid
    case assist(AssistRequest)
    case shortcuts

    var id: String {
        switch self {
        case .newTask(let r): return "new-\(r.id)"
        case .delegate(let t): return "delegate-\(t)"
        case .run(let r): return "run-\(r)"
        case .assist(let a): return "assist-\(a.id)"
        case .shortcuts: return "shortcuts"
        }
    }
}

/// Window-level UI state shared by pages (selected task drawer, Frog Mode, sheets).
@MainActor @Observable
final class UIState {
    /// Switching pages closes the task drawer (it belongs to the page it was opened from).
    var page: Page? = .today { didSet { if oldValue != page { inspected = nil } } }
    var inspected: String? // task uid shown in the inspector
    var frogMode: String? // task uid in Frog Mode
    var sheet: AppSheet?
    var project: String? { didSet { if oldValue != project { inspected = nil } } } // project uid open on the Projects page
    var projectTab = "overview"
    var composeRequest = "" // pre-filled request for the compose tab
    var analyzeRequest = "" // pre-filled request for the analyze tab
    var planningDate: Date? // optional target date when jumping to Planning

    func open(_ t: TaskItem) { inspected = t.uid }
    func openPlanning(on ymd: String) {
        planningDate = Day.parse(ymd)
        page = .planning
    }

    // Convenience accessors over `sheet` (setting nil only closes that kind of sheet).
    var newTask: NewTaskRequest? {
        get { if case .newTask(let r) = sheet { return r }; return nil }
        set { if let newValue { sheet = .newTask(newValue) } else if newTask != nil { sheet = nil } }
    }
    var delegateTask: String? {
        get { if case .delegate(let t) = sheet { return t }; return nil }
        set { if let newValue { sheet = .delegate(newValue) } else if delegateTask != nil { sheet = nil } }
    }
    var viewRun: String? {
        get { if case .run(let r) = sheet { return r }; return nil }
        set { if let newValue { sheet = .run(newValue) } else if viewRun != nil { sheet = nil } }
    }
    var assist: AssistRequest? {
        get { if case .assist(let a) = sheet { return a }; return nil }
        set { if let newValue { sheet = .assist(newValue) } else if assist != nil { sheet = nil } }
    }
    var showShortcuts: Bool {
        get { if case .shortcuts = sheet { return true }; return false }
        set { if newValue { sheet = .shortcuts } else if showShortcuts { sheet = nil } }
    }
}

struct NewTaskRequest: Identifiable {
    let id = UUID()
    var goalId: String?
    var plannedDate: String?
    var projectId: String?
}

struct AssistRequest: Identifiable {
    let id = UUID()
    var taskId: String
    var agent: AgentId
}
