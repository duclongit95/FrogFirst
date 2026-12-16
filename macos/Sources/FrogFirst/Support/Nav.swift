import Foundation

/// Sidebar pages, in the same order and with the same single-key shortcuts as the web version.
enum Page: String, CaseIterable, Identifiable, Hashable {
    case today, tasks, projects, week, matrix, pareto, goals, ideas, pomodoro, planning, ai, reports, settings
    var id: String { rawValue }

    var icon: String {
        switch self {
        case .today: return "sun.max"
        case .tasks: return "checklist"
        case .projects: return "folder"
        case .week: return "calendar"
        case .matrix: return "square.grid.2x2"
        case .pareto: return "chart.bar.xaxis"
        case .goals: return "target"
        case .ideas: return "lightbulb"
        case .pomodoro: return "timer"
        case .planning: return "list.bullet.clipboard"
        case .ai: return "sparkles"
        case .reports: return "chart.pie"
        case .settings: return "gearshape"
        }
    }

    var key: Character {
        switch self {
        case .today: return "t"
        case .tasks: return "k"
        case .projects: return "j"
        case .week: return "w"
        case .matrix: return "m"
        case .pareto: return "8"
        case .goals: return "g"
        case .ideas: return "i"
        case .pomodoro: return "p"
        case .planning: return "l"
        case .ai: return "a"
        case .reports: return "r"
        case .settings: return "s"
        }
    }

    /// Phase of the Swift rewrite in which the page arrives (for placeholders).
    var phase: Int {
        switch self {
        case .settings: return 1
        case .today, .tasks, .matrix, .pareto, .goals, .planning, .reports: return 2
        case .pomodoro: return 3
        case .ai: return 4
        case .ideas: return 5
        case .week: return 6
        case .projects: return 8
        }
    }
}
