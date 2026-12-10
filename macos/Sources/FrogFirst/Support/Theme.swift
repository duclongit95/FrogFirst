import SwiftUI
import FrogCore

/// Brand colours and ABCDE / Eisenhower palettes (same as the web design tokens).
enum Theme {
    static let navy = Color(hex: "#1F2A37")
    static let frog = Color(hex: "#3FA34D")
    static let orange = Color(hex: "#F59E0B")
    static let aiPurple = Color(hex: "#8B5CF6")

    static func abcde(_ a: Abcde?) -> Color {
        switch a {
        case .A: return Color(hex: "#DC2626")
        case .B: return Color(hex: "#F97316")
        case .C: return Color(hex: "#2563EB")
        case .D: return Color(hex: "#7C3AED")
        case .E: return Color(hex: "#6B7280")
        case nil: return .secondary
        }
    }

    static func quadrant(_ q: Quadrant?) -> Color {
        switch q {
        case .Q1: return Color(hex: "#DC2626")
        case .Q2: return Color(hex: "#16A34A")
        case .Q3: return Color(hex: "#2563EB")
        case .Q4, nil: return Color(hex: "#6B7280")
        }
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        let v = UInt64(s, radix: 16) ?? 0x3FA34D
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
