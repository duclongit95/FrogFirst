import Foundation

/// Lenient readers over `JSONSerialization` output, tolerant of MongoDB extended JSON
/// ({"$oid": …}, {"$date": …}) so backups from the Windows/Docker builds import cleanly.
public enum J {
    nonisolated(unsafe) static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    nonisolated(unsafe) static let isoNoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()

    public static func id(_ v: Any?) -> String? {
        switch v {
        case let s as String: return s.isEmpty ? nil : s
        case let n as NSNumber: return n.stringValue
        case let d as [String: Any]: return id(d["$oid"] ?? d["_id"] ?? d["id"])
        default: return nil
        }
    }

    public static func str(_ v: Any?) -> String? {
        switch v {
        case let s as String: return s
        case let n as NSNumber where CFGetTypeID(n) != CFBooleanGetTypeID(): return n.stringValue
        default: return nil
        }
    }

    public static func num(_ v: Any?) -> Double? {
        switch v {
        case let n as NSNumber where CFGetTypeID(n) != CFBooleanGetTypeID(): let d = n.doubleValue; return d.isFinite ? d : nil
        case let s as String: return Double(s.trimmingCharacters(in: .whitespaces))
        case let d as [String: Any]: return num(d["$numberInt"] ?? d["$numberDouble"] ?? d["$numberLong"])
        default: return nil
        }
    }

    public static func int(_ v: Any?) -> Int? { num(v).map { Int($0.rounded()) } }

    public static func bool(_ v: Any?) -> Bool? {
        switch v {
        case let n as NSNumber: return n.boolValue
        case let s as String: return ["true", "1", "yes"].contains(s.lowercased()) ? true : (["false", "0", "no"].contains(s.lowercased()) ? false : nil)
        default: return nil
        }
    }

    public static func date(_ v: Any?) -> Date? {
        switch v {
        case let s as String:
            if let d = iso.date(from: s) ?? isoNoFrac.date(from: s) { return d }
            if Day.isYmd(s) { return Day.parse(s) }
            return nil
        case let n as NSNumber where CFGetTypeID(n) != CFBooleanGetTypeID(): return Date(timeIntervalSince1970: n.doubleValue / 1000)
        case let d as [String: Any]: return date(d["$date"] ?? d["$numberLong"])
        default: return nil
        }
    }

    public static func strings(_ v: Any?) -> [String] {
        (v as? [Any])?.compactMap { str($0)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } ?? []
    }

    public static func isoString(_ d: Date?) -> Any { d.map { iso.string(from: $0) } ?? NSNull() }
    public static func orNull(_ v: Any?) -> Any { v ?? NSNull() }
}
