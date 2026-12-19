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

    /// True when `date` falls on Saturday or Sunday in local time.
    public static func isWeekend(_ date: Date) -> Bool {
        let w = calendar.component(.weekday, from: date) // 1 = Sunday, 7 = Saturday
        return w == 1 || w == 7
    }

    /// True when `s` (YYYY-MM-DD) falls on Saturday or Sunday.
    public static func isWeekend(_ s: String) -> Bool {
        guard let d = parse(s) else { return false }
        return isWeekend(d)
    }

    /// Next working day (Mon–Fri) after `s`: Friday, Saturday and Sunday all advance to Monday.
    public static func nextWorkday(_ s: String) -> String {
        guard let d = parse(s) else { return s }
        let weekday = calendar.component(.weekday, from: d) // 1 = Sunday ... 7 = Saturday
        let delta: Int
        switch weekday {
        case 6: delta = 3 // Friday -> Monday
        case 7: delta = 2 // Saturday -> Monday
        default: delta = 1 // Sun–Thu -> next day (Mon–Fri)
        }
        return addDays(s, delta)
    }

    /// Next working day (Mon–Fri) at local midnight after `date`.
    public static func nextWorkday(_ date: Date) -> Date {
        parse(nextWorkday(ymd(date))) ?? date
    }

    /// True when `date` falls on Friday in local time.
    public static func isFriday(_ date: Date) -> Bool {
        calendar.component(.weekday, from: date) == 6
    }

    /// True when `s` (YYYY-MM-DD) falls on Friday.
    public static func isFriday(_ s: String) -> Bool {
        guard let d = parse(s) else { return false }
        return isFriday(d)
    }

    /// Human-readable weekday name in Vietnamese (`"thứ Hai"`, `"Chủ Nhật"`) or English (`"Monday"`, `"Sunday"`).
    public static func weekdayName(_ s: String, language: String = "vi") -> String {
        guard let d = parse(s) else { return s }
        let w = calendar.component(.weekday, from: d) // 1 = Sun ... 7 = Sat
        if language == "en" {
            switch w {
            case 1: return "Sunday"
            case 2: return "Monday"
            case 3: return "Tuesday"
            case 4: return "Wednesday"
            case 5: return "Thursday"
            case 6: return "Friday"
            case 7: return "Saturday"
            default: return s
            }
        } else {
            switch w {
            case 1: return "Chủ Nhật"
            case 2: return "thứ Hai"
            case 3: return "thứ Ba"
            case 4: return "thứ Tư"
            case 5: return "thứ Năm"
            case 6: return "thứ Sáu"
            case 7: return "thứ Bảy"
            default: return s
            }
        }
    }

    /// Short weekday label (`"T2"`–`"CN"` in vi, `"Mon"`–`"Sun"` in en).
    public static func shortWeekday(_ s: String, language: String = "vi") -> String {
        guard let d = parse(s) else { return s }
        let w = calendar.component(.weekday, from: d)
        if language == "en" {
            let names = ["", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            return w >= 1 && w <= 7 ? names[w] : s
        } else {
            let names = ["", "CN", "T2", "T3", "T4", "T5", "T6", "T7"]
            return w >= 1 && w <= 7 ? names[w] : s
        }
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
