import SwiftUI
import Observation

/// vi/en strings shared with the web version (Strings.swift is generated from its i18n files).
/// Usage: `l.t("nav.today")`, `l.t("filter.count", ["n": 3])`.
@MainActor @Observable
final class L10n {
    var language: String

    init(language: String = "vi") { self.language = language }

    func t(_ key: String, _ args: [String: Any] = [:]) -> String {
        let table = language == "en" ? Strings.en : Strings.vi
        var s = table[key] ?? Strings.vi[key] ?? key
        for (k, v) in args { s = s.replacingOccurrences(of: "{\(k)}", with: "\(v)") }
        return s
    }

    func list(_ key: String) -> [String] {
        (language == "en" ? Strings.enLists : Strings.viLists)[key] ?? Strings.viLists[key] ?? []
    }
}
