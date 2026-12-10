import Foundation

// Pure helpers for the week time-blocking calendar (port of frontend/src/lib/calendar.js).
public enum WeekGrid {
    public static let dayStart = 6 * 60 // 06:00
    public static let dayEnd = 22 * 60 // 22:00
    public static let slot = 30

    /// A task's estimate rounded UP to a multiple of 30 min (min 30).
    public static func blockDuration(_ estimateMin: Double?) -> Int {
        guard let e = estimateMin, e.isFinite, e > 0 else { return slot }
        return Int((e / Double(slot)).rounded(.up)) * slot
    }

    /// Block for a drop at `startMin`; keeps the duration but never past 22:00 (min one slot).
    public static func dropBlock(startMin: Int, durationMin: Int) -> (start: String, end: String) {
        let snapped = Int((Double(startMin) / Double(slot)).rounded(.down)) * slot
        let start = max(dayStart, min(dayEnd - slot, snapped))
        let end = min(dayEnd, start + max(slot, durationMin))
        return (HM.fromMin(start), HM.fromMin(end))
    }

    public struct Block: Equatable, Sendable {
        public var id: String
        public var startMin: Int
        public var endMin: Int
        public var lane = 0
        public var lanes = 1
    }

    /// Side-by-side lanes for overlapping blocks of one day.
    public static func layoutDay(_ blocks: [(id: String, start: String, end: String)]) -> [Block] {
        let items = stableSorted(blocks.compactMap { b -> Block? in
            guard let s = HM.toMin(b.start), let e = HM.toMin(b.end) else { return nil }
            return Block(id: b.id, startMin: s, endMin: e <= s ? s + slot : e)
        }) { a, b in a.startMin != b.startMin ? a.startMin < b.startMin : a.endMin > b.endMin }

        var out: [Block] = []
        var cluster: [Block] = []
        var clusterEnd = -1
        func flush() {
            var laneEnds: [Int] = []
            for i in cluster.indices {
                if let lane = laneEnds.firstIndex(where: { $0 <= cluster[i].startMin }) {
                    laneEnds[lane] = cluster[i].endMin; cluster[i].lane = lane
                } else {
                    cluster[i].lane = laneEnds.count; laneEnds.append(cluster[i].endMin)
                }
            }
            for i in cluster.indices { cluster[i].lanes = laneEnds.count }
            out += cluster
            cluster = []
        }
        for it in items {
            if !cluster.isEmpty && it.startMin >= clusterEnd { flush(); clusterEnd = -1 }
            cluster.append(it)
            clusterEnd = max(clusterEnd, it.endMin)
        }
        if !cluster.isEmpty { flush() }
        return out
    }

    public struct Geometry: Equatable, Sendable {
        public var top: Double, height: Double
        public var clippedTop: Bool, clippedBottom: Bool
    }

    /// Visible geometry in slot units, clipped to 06:00–22:00 (nil when fully outside).
    public static func geometry(startMin: Int, endMin: Int) -> Geometry? {
        let s = max(dayStart, startMin), e = min(dayEnd, endMin)
        guard e > s else { return nil }
        return Geometry(top: Double(s - dayStart) / Double(slot), height: Double(e - s) / Double(slot),
                        clippedTop: startMin < dayStart, clippedBottom: endMin > dayEnd)
    }

    /// Position (in slots) of "now" inside the grid, or nil outside 06:00–22:00.
    public static func nowOffset(_ date: Date = Date()) -> Double? {
        let m = HM.minutesOfDay(date)
        return m < dayStart || m > dayEnd ? nil : Double(m - dayStart) / Double(slot)
    }
}
