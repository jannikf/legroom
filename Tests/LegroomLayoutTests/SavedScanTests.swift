import Foundation
import LegroomCore
import Testing
@testable import Legroom

@MainActor
@Test func opensWithTheLastScan() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "legroom-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let archive = Archive(folder: folder)
    #expect(AppModel(isDemo: false, archive: archive).phase == .welcome)

    let now = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded()), day: TimeInterval = 86_400
    let root = FileNode(name: "Macintosh HD", path: "/", bytes: 900_000_000, isDirectory: true)
    // An earlier scan, and the record of the last one itself.
    for (ago, bytes) in [(2 * day, Int64(500_000_000)), (-1, 900_000_000)] { try archive.save(ScanRecord(date: now.addingTimeInterval(-ago), free: 0, sizes: ["/": bytes])) }
    try archive.keep(SavedScan(root: root, blocked: ["/x"], date: now, hadFullAccess: true, comparedWith: now.addingTimeInterval(-2 * day)))
    let model = AppModel(isDemo: false, archive: archive)
    #expect(model.phase == .ready && model.root?.bytes == 900_000_000 && model.scannedAt == now && model.blocked == ["/x"])
    #expect(model.records.map(\.date) == [now.addingTimeInterval(-2 * day)] && model.comparedWith == model.records.first?.date)
    // It's recent, so there's nothing to measure again.
    model.refreshIfOld()
    #expect(!model.isRefreshing)
}
