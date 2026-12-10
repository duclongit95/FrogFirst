import Foundation

/// Local-time day helpers. Days are "YYYY-MM-DD" strings, times of day are "HH:mm" strings,
/// exactly like the web version, so backups stay compatible.
public enum Day {
    public static var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.firstWeekday = 2 // Monday
        return c
    }()

    /// YYYY-MM-DD of a date in local time.
    public static func ymd(_ date: Date = Date()) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// Parse YYYY-MM-DD as local midnight.
    public static func parse(_ s: String) -> Date? {
        guard isYmd(s) else { return nil }
        let p = s.split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    public static func addDays(_ s: String, _ n: Int) -> String {
        guard let d = parse(s), let r = calendar.date(byAdding: .day, value: n, to: d) else { return s }
        return ymd(r)
    }

    /// Monday (YYYY-MM-DD) of the week containing `s`.
    public static func weekStart(_ s: String) -> String {
        guard let d = parse(s) else { return s }
        let weekday = calendar.component(.weekday, from: d) // 1 = Sunday
        let dow = (weekday + 5) % 7 // Mon = 0
        return addDays(s, -dow)
    }

    /// Date at `hm` (HH:mm) on day `s`.
    public static func at(_ s: String, _ hm: String) -> Date? {
        guard let d = parse(s), let m = HM.toMin(hm) else { return nil }
        return calendar.date(byAdding: .minute, value: m, to: d)
    }

    public static func isYmd(_ s: String?) -> Bool {
        guard let s, s.count == 10 else { return false }
        return s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
    }
}

public enum HM {
    /// "H:mm" / "HH:mm" -> minutes since midnight (nil when invalid).
    public static func toMin(_ hm: String?) -> Int? {
        guard let hm, hm.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil else { return nil }
        let p = hm.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2, p[1] < 60 else { return nil }
        return p[0] * 60 + p[1]
    }

    public static func fromMin(_ minutes: Int) -> String {
        let m = Swift.max(0, Swift.min(24 * 60 - 1, minutes))
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    /// Strict HH:mm, 00:00–23:59.
    public static func isValid(_ s: String?) -> Bool {
        guard let s else { return false }
        return s.range(of: #"^([01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil
    }

    public static func minutesOfDay(_ date: Date) -> Int {
        let c = Day.calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

func roundTo(_ n: Double, _ d: Int) -> Double {
    let f = pow(10.0, Double(d))
    return (n * f).rounded() / f
}
