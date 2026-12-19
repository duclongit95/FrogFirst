import Foundation
import Testing
@testable import FrogCore

@Test func autoBackupNamesRoundTrip() {
    #expect(AutoBackup.fileName(for: "2026-12-18") == "frogfirst-auto-2026-12-18.json")
    #expect(AutoBackup.day(of: "frogfirst-auto-2026-12-18.json") == "2026-12-18")
}

@Test func autoBackupRejectsOtherFiles() {
    for name in ["frogfirst-backup-2026-12-18.json", "frogfirst-auto-2026-12-18.json.tmp", "frogfirst-auto-2026-13-40.json",
                 "frogfirst-auto-latest.json", "notes.txt", "FrogFirst.store", "frogfirst-auto-2026-12-18.JSON", ""] {
        #expect(!AutoBackup.isAutoBackup(name), "\(name)")
    }
}

@Test func autoBackupIsDueOncePerDay() {
    #expect(AutoBackup.isDue(existing: [], today: "2026-12-18"))
    #expect(AutoBackup.isDue(existing: ["frogfirst-auto-2026-12-17.json", "frogfirst-backup-2026-12-18.json"], today: "2026-12-18"))
    #expect(!AutoBackup.isDue(existing: ["frogfirst-auto-2026-12-18.json"], today: "2026-12-18"))
}

@Test func autoBackupLatestDay() {
    #expect(AutoBackup.latestDay([]) == nil)
    #expect(AutoBackup.latestDay(["frogfirst-auto-2026-11-30.json", "frogfirst-auto-2026-12-02.json", "x.json"]) == "2026-12-02")
}

@Test func autoBackupPrunesOnlyOldestAutoFiles() {
    let days = (0..<20).map { Day.addDays("2026-12-18", -$0) }
    let autos = days.map(AutoBackup.fileName(for:))
    let others = ["frogfirst-backup-2020-01-01.json", "readme.txt", "frogfirst-auto-bad.json"]
    let prune = AutoBackup.filesToPrune((autos + others).shuffled(), keep: 14)
    #expect(Set(prune) == Set(autos.suffix(6)))
    #expect(prune.allSatisfy { !others.contains($0) })
    #expect(AutoBackup.filesToPrune(Array(autos.prefix(14))).isEmpty)
    #expect(AutoBackup.filesToPrune(autos, keep: 0).count == 20)
    #expect(AutoBackup.filesToPrune(autos, keep: -3).count == 20)
}
