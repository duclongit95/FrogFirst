import Foundation
import Testing
@testable import FrogCore

@Test func durationsRoundUpTo30() {
    let estimates: [Double?] = [nil, 10, 30, 31, 50, 150]
    #expect(estimates.map { WeekGrid.blockDuration($0) } == [30, 30, 30, 60, 60, 150])
}

@Test func dropBlockSnapsAndClamps() {
    func d(_ hm: String, _ dur: Int) -> [String] { let b = WeekGrid.dropBlock(startMin: HM.toMin(hm)!, durationMin: dur); return [b.start, b.end] }
    #expect(d("09:00", 60) == ["09:00", "10:00"])
    #expect(d("09:17", 30) == ["09:00", "09:30"])
    #expect(d("21:00", 120) == ["21:00", "22:00"])
    #expect(d("21:45", 30) == ["21:30", "22:00"])
    #expect(d("05:00", 30) == ["06:00", "06:30"])
}

@Test func layoutDayLanes() {
    let out = WeekGrid.layoutDay([("a", "09:00", "10:00"), ("b", "09:30", "11:00"), ("c", "10:00", "10:30"), ("d", "13:00", "13:30")])
    let by = Dictionary(uniqueKeysWithValues: out.map { ($0.id, $0) })
    #expect(by["a"]!.lane == 0)
    #expect(by["b"]!.lane == 1)
    #expect(by["c"]!.lane == 0)
    #expect(by["a"]!.lanes == 2)
    #expect(by["c"]!.lanes == 2)
    #expect(by["d"]!.lane == 0)
    #expect(by["d"]!.lanes == 1)
}

@Test func layoutDayThreeWayAndBadBlocks() {
    let out = WeekGrid.layoutDay([("a", "08:00", "09:00"), ("b", "08:00", "08:30"), ("c", "08:15", "08:45"),
                                  ("bad", "x", "09:00"), ("rev", "12:00", "11:00")])
    #expect(out.count == 4)
    #expect(out.filter { $0.startMin < 600 }.map(\.lanes) == [3, 3, 3])
    let rev = out.first { $0.id == "rev" }!
    #expect(rev.endMin - rev.startMin == 30)
}

@Test func geometryAndNowLine() {
    #expect(WeekGrid.geometry(startMin: 360, endMin: 450) == .init(top: 0, height: 3, clippedTop: false, clippedBottom: false))
    #expect(WeekGrid.geometry(startMin: 300, endMin: 390) == .init(top: 0, height: 1, clippedTop: true, clippedBottom: false))
    #expect(WeekGrid.geometry(startMin: 1350, endMin: 1380) == nil)
    #expect(WeekGrid.nowOffset(local(2026, 12, 5, 7, 15)) == 2.5)
    #expect(WeekGrid.nowOffset(local(2026, 12, 5, 23)) == nil)
    #expect(HM.fromMin(HM.toMin("13:05")!) == "13:05")
}
