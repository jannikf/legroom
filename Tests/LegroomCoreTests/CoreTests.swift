import Foundation
import Testing
@testable import LegroomCore

/// A throwaway home folder on disk.
final class TemporaryHome {
    let path: String

    init() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("legroom-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        path = String(cString: realpath(base.path, nil))
    }
    deinit { try? FileManager.default.removeItem(atPath: path) }

    @discardableResult
    func file(_ relative: String, bytes: Int = 40_000) throws -> String {
        let url = URL(fileURLWithPath: path + "/" + relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((0..<bytes).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: url)
        return url.path
    }
    func exists(_ relative: String) -> Bool { FileManager.default.fileExists(atPath: path + "/" + relative) }
}

private func rule(_ action: Rule.Action, _ paths: String...) -> Rule {
    Rule(id: "test", title: "Test", symbol: "x", action: action, paths: paths, what: "", consequence: "")
}

@Suite struct ScannerTests {
    @Test func addsUpAndListsLargeItemsOnly() async throws {
        let home = try TemporaryHome()
        try home.file("a/big", bytes: 200_000)
        try home.file("a/b/c/d/e/f/g/h/deep", bytes: 200_000)
        try home.file("a/small", bytes: 5_000)
        let scan = try await DiskScanner(root: home.path, displayRoot: "/Users/me", minimumNodeBytes: 100_000).scan()
        #expect(scan.root.bytes >= 405_000)
        #expect(scan.root.node(at: "/Users/me/a/big") != nil)
        #expect(scan.root.node(at: "/Users/me/a/b/c/d/e/f/g/h/deep") != nil)
        #expect(scan.root.node(at: "/Users/me/a/small") == nil)
        #expect(try #require(scan.root.node(at: "/Users/me/a")).smallItemsBytes >= 5_000)
    }

    @Test func countsHardLinksOnceAndIgnoresSymlinks() async throws {
        let home = try TemporaryHome()
        let file = try home.file("one", bytes: 400_000)
        try FileManager.default.linkItem(atPath: file, toPath: home.path + "/two")
        try FileManager.default.createSymbolicLink(atPath: home.path + "/loop", withDestinationPath: home.path)
        let scan = try await DiskScanner(root: home.path, displayRoot: "/x", minimumNodeBytes: 0).scan()
        #expect(scan.root.bytes < 500_000)
    }

    @Test func countsClonesOnceAndAlwaysInTheSameFolder() async throws {
        let home = try TemporaryHome()
        let original = try home.file("b/original", bytes: 400_000)
        try home.file("a/other", bytes: 400_000)
        for name in ["c", "a"] {
            try FileManager.default.createDirectory(atPath: home.path + "/" + name, withIntermediateDirectories: true)
            #expect(clonefile(original, home.path + "/\(name)/clone", 0) == 0)
        }
        for _ in 0..<3 {
            let root = try await DiskScanner(root: home.path, displayRoot: "/x", minimumNodeBytes: 100_000).scan().root
            #expect((800_000..<900_000).contains(root.bytes))
            #expect((800_000..<900_000).contains(try #require(root.node(at: "/x/a")).bytes))
            #expect(root.node(at: "/x/b") == nil && root.node(at: "/x/c") == nil)
        }
    }

    @Test func countsSparseFilesByWhatTheyUse() async throws {
        let home = try TemporaryHome()
        let file = try home.file("disk.img", bytes: 10)
        #expect(truncate(file, 5_000_000_000) == 0)
        let scan = try await DiskScanner(root: home.path, displayRoot: "/x").scan()
        #expect(scan.root.bytes < 50_000_000)
    }

    @Test func reportsFoldersItCannotRead() async throws {
        let home = try TemporaryHome()
        try home.file("secret/file")
        chmod(home.path + "/secret", 0)
        defer { chmod(home.path + "/secret", 0o700) }
        let scan = try await DiskScanner(root: home.path, displayRoot: "/x").scan()
        #expect(scan.blocked == ["/x/secret"])
    }

    @Test func updatingAdjustsEveryFolderAbove() {
        let leaf = FileNode(name: "c", path: "/a/b/c", bytes: 60, isDirectory: true)
        let b = FileNode(name: "b", path: "/a/b", bytes: 80, isDirectory: true, children: [leaf])
        let root = FileNode(name: "", path: "/", bytes: 100, isDirectory: true,
                            children: [FileNode(name: "a", path: "/a", bytes: 90, isDirectory: true, children: [b])])
        let updated = root.updating("/a/b/c", with: nil)
        #expect(updated.bytes == 40)
        #expect(updated.node(at: "/a/b")?.bytes == 20)
        #expect(updated.node(at: "/a/b/c") == nil)
    }
}

@Suite struct CleanerTests {
    @Test func deletesContentsAndKeepsTheFolder() throws {
        let home = try TemporaryHome()
        try home.file("Library/Caches/thing/x")
        try home.file("Library/Caches/other/y")
        let outcome = Cleaner(home: home.path).clear([home.path + "/Library/Caches/thing"],
                                                     for: rule(.delete, "~/Library/Caches/thing"))
        #expect(outcome.failures.isEmpty)
        #expect(home.exists("Library/Caches/thing"))
        #expect(!home.exists("Library/Caches/thing/x"))
        #expect(home.exists("Library/Caches/other/y"))
    }

    @Test func refusesAnythingTheRuleDoesNotDescribe() throws {
        let home = try TemporaryHome()
        try home.file("Documents/x")
        let cleaner = Cleaner(home: home.path)
        let caches = rule(.delete, "~/Library/*")
        #expect(throws: Cleaner.Refusal.notInRule) { try cleaner.check(home.path + "/Documents", for: caches) }
        #expect(throws: Cleaner.Refusal.outsideHome) { try cleaner.check(home.path + "/Library/../Documents", for: caches) }
        #expect(throws: Cleaner.Refusal.outsideHome) { try cleaner.check("/Library/Caches", for: rule(.delete, "/Library/Caches")) }
        #expect(throws: Cleaner.Refusal.outsideHome) { try cleaner.check(home.path, for: rule(.delete, "~")) }
        #expect(throws: Cleaner.Refusal.notClearable) { try cleaner.check(home.path + "/Documents", for: rule(.manual, "~/Documents")) }
    }

    @Test func neverFollowsSymlinks() throws {
        let home = try TemporaryHome()
        try home.file("Documents/keep/x")
        try home.file("Library/y")
        try FileManager.default.createSymbolicLink(atPath: home.path + "/Library/cache", withDestinationPath: home.path + "/Documents")
        let cleaner = Cleaner(home: home.path)
        let direct = cleaner.clear([home.path + "/Library/cache"], for: rule(.delete, "~/Library/cache"))
        let through = cleaner.clear([home.path + "/Library/cache/keep"], for: rule(.delete, "~/Library/cache/keep"))
        #expect(direct.cleared.isEmpty && through.cleared.isEmpty)
        #expect(home.exists("Documents/keep/x"))
    }

    @Test func aLinkInsideACacheIsRemovedButNotItsTarget() throws {
        let home = try TemporaryHome()
        try home.file("Documents/x")
        try home.file("cache/y")
        try FileManager.default.createSymbolicLink(atPath: home.path + "/cache/link", withDestinationPath: home.path + "/Documents")
        _ = Cleaner(home: home.path).clear([home.path + "/cache"], for: rule(.delete, "~/cache"))
        #expect(!home.exists("cache/link"))
        #expect(home.exists("Documents/x"))
    }
}

@Suite struct CatalogueTests {
    @Test func idsAreUnique() {
        #expect(Set(Catalogue.rules.map(\.id)).count == Catalogue.rules.count)
    }

    @Test func clearableRulesStayInsideHomeAndAreSpecific() {
        for rule in Catalogue.rules where rule.action != .manual {
            for path in rule.paths {
                #expect(path.hasPrefix("~/"), "\(rule.id)")
                #expect(path.split(separator: "/").count >= 3, "\(rule.id): \(path) is too broad")
                #expect(!path.hasSuffix("/*"), "\(rule.id)")
            }
        }
    }

    /// Overlap would count the same space twice, and could clear something under another rule's promise.
    @Test func rulesDoNotOverlap() {
        let all = Catalogue.rules.flatMap { rule in rule.paths.map { (rule.id, $0.split(separator: "/").map(String.init)) } }
        for (i, a) in all.enumerated() {
            for b in all.dropFirst(i + 1) {
                let overlaps = zip(a.1, b.1).allSatisfy { PathPattern.matches($0, $1) || PathPattern.matches($1, $0) }
                #expect(!overlaps, "\(a.0) and \(b.0)")
            }
        }
    }
}

@Suite struct BreakdownTests {
    @Test func clearableSpaceIsAPartOfItsOwn() {
        func folder(_ path: String, _ bytes: Int64, _ purgeable: Int64, _ children: [FileNode] = []) -> FileNode {
            FileNode(name: (path as NSString).lastPathComponent, path: path, bytes: bytes, isDirectory: true, children: children, purgeable: purgeable)
        }
        let library = folder("/Users/me/Pictures/P.photoslibrary", 300, 250)
        let root = folder("/", 500, 250, [folder("/Users", 400, 250, [folder("/Users/me", 400, 250, [folder("/Users/me/Pictures", 310, 250, [library])])])])
        func breakdown(purgeable: Int64) -> Breakdown {
            Breakdown(scan: ScanResult(root: root, blocked: []), usage: VolumeUsage(total: 1000, free: 200, dataUsed: 700, purgeable: purgeable), home: "/Users/me")
        }
        // The scan found 250 of it; the other 20 is somewhere it couldn't read. Then macOS offers less than was found, or none.
        for (purgeable, photos, unread) in [(270, 50, 180), (125, 175, 200), (0, 300, 200)] as [(Int64, Int64, Int64)] {
            let parts = breakdown(purgeable: purgeable)
            #expect(parts[.photos] == photos && parts[.unread] == unread && parts[.purgeable] == purgeable)
            #expect(parts.purgeablePhotos == 300 - photos)
            #expect(Breakdown.Part.allCases.reduce(0) { $0 + parts[$1] } == 1000)
        }
    }

    @Test func partsAddUpToTheDisk() {
        func folder(_ path: String, _ bytes: Int64, _ children: [FileNode] = []) -> FileNode {
            FileNode(name: (path as NSString).lastPathComponent, path: path, bytes: bytes, isDirectory: true, children: children)
        }
        let me = folder("/Users/me", 300, [
            folder("/Users/me/Pictures", 100, [folder("/Users/me/Pictures/Photos Library.photoslibrary", 90)]),
            folder("/Users/me/Library", 120, [folder("/Users/me/Library/Developer", 50)]),
        ])
        let root = folder("/", 500, [folder("/Users", 310, [me]), folder("/Applications", 80)])
        let usage = VolumeUsage(total: 1000, free: 200, dataUsed: 700)
        let breakdown = Breakdown(scan: ScanResult(root: root, blocked: []), usage: usage, home: "/Users/me")
        #expect(breakdown[.photos] == 90)
        #expect(breakdown[.appData] == 70)
        #expect(breakdown[.developer] == 50)
        #expect(breakdown[.files] == 100)
        #expect(breakdown[.unread] == 200)
        #expect(breakdown[.system] == 110 + 100)
        #expect(Breakdown.Part.allCases.reduce(0) { $0 + breakdown[$1] } == 1000)
    }

    @Test func readsTheRealDisk() throws {
        let usage = try VolumeUsage.current(path: "/")
        #expect(usage.total > 0 && usage.free > 0 && usage.dataUsed > 0)
        #expect(usage.dataUsed + usage.free <= usage.total)
        let finder = try #require(URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage)
        #expect(abs(usage.available - finder) < 1_000_000_000)
    }
}
