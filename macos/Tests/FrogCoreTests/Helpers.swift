import Foundation
@testable import FrogCore

/// Local date like JS `new Date(y, m-1, d, h, min)`.
func local(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
    Day.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}
