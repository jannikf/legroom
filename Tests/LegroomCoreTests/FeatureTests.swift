import AppKit
import Foundation
import Testing
@testable import LegroomCore

private func node(_ path: String, _ bytes: Int64, _ children: [FileNode] = []) -> FileNode {
    FileNode(name: (path as NSString).lastPathComponent, path: path, bytes: bytes, isDirectory: true, children: children)
}

@Suite struct PickedItemsTests {
    @Test func refusesWhatShouldNeverMove() throws {
        let home = try TemporaryHome()
        for file in ["Documents/a", "Library/Caches/x/a", "Library/Mail/a", "Library/Keychains/a", "Library/CloudStorage/OneDrive/a",
                     "Library/Mobile Documents/a", "Pictures/P.photoslibrary/originals/a", ".ssh/id"] { try home.file(file) }
        let cleaner = Cleaner(home: home.path)
        func refusal(_ path: String) -> Cleaner.PickRefusal? {
            do { try cleaner.checkPicked(path); return nil } catch { return error }
        }
        #expect(refusal(home.path) == .outside)
        #expect(refusal(home.path + "/") == .outside)
        #expect(refusal("/") == .outside)
        #expect(refusal("/System/Library") == .outside)
        #expect(refusal("/Applications") == .outside)
        #expect(refusal(home.path + "/Documents/../Library") == .outside)
        #expect(refusal(home.path + "/Documents") == .essential)
        #expect(refusal(home.path + "/Library") == .essential)
        #expect(refusal(home.path + "/Library/Caches") == .essential)
        #expect(refusal(home.path + "/Library/Mail/a") == .essential)
        #expect(refusal(home.path + "/Library/Keychains/a") == .essential)
        #expect(refusal(home.path + "/.ssh/id") == .essential)
        #expect(refusal(home.path + "/Library/CloudStorage/OneDrive/a") == .cloud)
        #expect(refusal(home.path + "/Library/Mobile Documents/a") == .cloud)
        #expect(refusal(home.path + "/Pictures/P.photoslibrary") == .essential)
        #expect(refusal(home.path + "/Pictures/P.photoslibrary/originals/a") == .insidePackage)
        #expect(refusal(home.path + "/nothing") == .missing)
        #expect(refusal(home.path + "/Documents/a") == nil)
        #expect(refusal(home.path + "/Library/Caches/x") == nil)
        try FileManager.default.createSymbolicLink(atPath: home.path + "/link", withDestinationPath: home.path + "/Documents")
        #expect(refusal(home.path + "/link/a") == .symlink)
    }

    @Test func foldersCoverWhatIsInThem() {
        #expect(Cleaner.withoutNested(["/a/b", "/a/b/c", "/a/bc", "/a/b"]) == ["/a/b", "/a/bc"])
    }
}

@Suite struct FileFeatureTests {
    @Test func findsExactDuplicatesAndKeepsTheOneOutsideDownloads() throws {
        let home = try TemporaryHome()
        try home.file("Downloads/copy.bin", bytes: 300_000)
        try home.file("Documents/original.bin", bytes: 300_000)
        let other = try home.file("Documents/same length.bin", bytes: 300_000)
        // Same length and same beginning, different end.
        let handle = try #require(FileHandle(forWritingAtPath: other))
        try handle.seek(toOffset: 299_999); try handle.write(contentsOf: Data([0xAB])); try handle.close()
        try FileManager.default.linkItem(atPath: home.path + "/Documents/original.bin", toPath: home.path + "/Documents/link.bin")
        try home.file(".hidden/copy.bin", bytes: 300_000)
        try home.file("Library/copy.bin", bytes: 300_000)
        let files = try FileIndex(home: home.path).files(atLeast: 100_000)
        let groups = try DuplicateGroup.find(in: files, home: home.path)
        let group = try #require(groups.first)
        #expect(groups.count == 1 && group.files.count == 2)
        #expect(group.files[0].path.contains("/Documents/"))
        #expect(group.isSafe(removing: [group.files[1].path]))
        #expect(!group.isSafe(removing: Set(group.files.map(\.path))))
        let keptIn = (group.files[0].path as NSString).deletingLastPathComponent
        #expect(!group.isSafe(removing: [group.files[1].path, keptIn]))
        try FileManager.default.removeItem(atPath: group.files[0].path)
        #expect(!group.isSafe(removing: [group.files[1].path]))
    }

    @Test func clonesAreNotWorthListingAsDuplicates() throws {
        let home = try TemporaryHome()
        let original = try home.file("Downloads/a.bin", bytes: 300_000)
        #expect(clonefile(original, home.path + "/clone.bin", 0) == 0)
        func groups() throws -> [DuplicateGroup] {
            try DuplicateGroup.find(in: FileIndex(home: home.path).files(atLeast: 100_000), home: home.path)
        }
        #expect(try groups().isEmpty)
        // A real copy is worth removing, and it's the one that goes.
        let copy = try home.file("copy.bin", bytes: 300_000)
        let group = try #require(try groups().first)
        #expect(group.files.count == 2 && group.files[1].path == copy)
        #expect(group.spare == group.files[1].bytes)
    }

    @Test func settingsStayWhenTheAppCannotGo() throws {
        let home = try TemporaryHome()
        try home.file("Library/Preferences/com.x.gone.plist")
        let app = home.path + "/Applications/Gone.app", settings = home.path + "/Library/Preferences/com.x.gone.plist"
        let outcome = Cleaner(home: home.path).moveToBin([app, settings], first: app)
        #expect(outcome.cleared.isEmpty)
        #expect(Array(outcome.failures.keys) == [app])
        #expect(FileManager.default.fileExists(atPath: settings))
    }

    @Test func canLeaveOutRepositories() throws {
        let home = try TemporaryHome()
        try home.file("work/.git/x"); try home.file("work/icon.png"); try home.file("trip/photo.png")
        let index = FileIndex(home: home.path)
        #expect(try index.files(atLeast: 0).count == 2)
        #expect(try index.files(atLeast: 0, includingRepositories: false).map(\.name) == ["photo.png"])
    }

    @Test func groupsPicturesThatLookAlike() throws {
        let home = try TemporaryHome()
        func picture(_ name: String, _ draw: @escaping (NSRect) -> Void) throws {
            let image = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 300, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
            draw(NSRect(x: 0, y: 0, width: 400, height: 300))
            NSGraphicsContext.restoreGraphicsState()
            let url = URL(fileURLWithPath: home.path + "/" + name)
            try #require(image.representation(using: .png, properties: [:])).write(to: url)
        }
        func sun(_ x: CGFloat) -> (NSRect) -> Void {
            { NSColor.blue.setFill(); $0.fill(); NSColor.yellow.setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: 90, width: 120, height: 120)).fill() }
        }
        try picture("a.png", sun(100))
        try picture("b.png", sun(102))
        try picture("c.png") { rect in
            NSColor.white.setFill(); rect.fill(); NSColor.black.setFill()
            for x in stride(from: 0, to: 400, by: 20) { NSRect(x: x, y: 0, width: 8, height: 300).fill() }
        }
        for (i, name) in ["a.png", "b.png", "c.png"].enumerated() {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000 + Double(i))],
                                                  ofItemAtPath: home.path + "/" + name)
        }
        let groups = try SimilarPhotos.find(in: FileIndex(home: home.path).files(atLeast: 0))
        #expect(groups.map { Set($0.files.map(\.name)) } == [["a.png", "b.png"]])
    }
}

@Suite struct AppTests {
    private func app(_ name: String, _ id: String) -> InstalledApp {
        InstalledApp(path: "/Applications/\(name).app", name: name, bundleID: id, bytes: 0, lastUsed: nil)
    }

    @Test func leftoversMatchExactlyAndSpareOtherApps() throws {
        let home = try TemporaryHome()
        for file in ["Application Support/Pen/a", "Application Support/Pencil/a", "Caches/com.pen.app/a", "Preferences/com.pen.app.plist",
                     "Containers/com.pen.app.share/a", "Containers/com.pen.app.pro/a", "Containers/com.pen.app.pro.share/a"] {
            try home.file("Library/" + file)
        }
        let pen = app("Pen", "com.pen.app"), pro = app("Pen Pro", "com.pen.app.pro")
        let found = Leftovers(home: home.path, apps: [pen, pro]).paths(for: pen).map { $0.dropFirst(home.path.count + 9) }
        #expect(found == ["Application Support/Pen", "Caches/com.pen.app", "Containers/com.pen.app.share", "Preferences/com.pen.app.plist"])
        let copy = InstalledApp(path: "/Applications/Old/Pen.app", name: "Pen", bundleID: "com.pen.app", bytes: 0, lastUsed: nil)
        #expect(Leftovers(home: home.path, apps: [pen, copy]).paths(for: pen).isEmpty)
    }

    @Test func leftoversUseTheInternalNameButNeverLeaveTheLibrary() throws {
        let home = try TemporaryHome()
        try home.file("Library/Application Support/Code/a")
        try home.file("Documents/a")
        func editor(_ internalName: String) -> InstalledApp {
            InstalledApp(path: "/Applications/Editor Code.app", name: "Editor Code", bundleID: "com.x.editor", bytes: 0, lastUsed: nil, internalName: internalName)
        }
        func found(_ app: InstalledApp, _ others: InstalledApp...) -> [String] { Leftovers(home: home.path, apps: [app] + others).paths(for: app) }
        #expect(found(editor("Code")) == [home.path + "/Library/Application Support/Code"])
        #expect(found(editor("Code"), app("code", "com.y.code")).isEmpty)
        #expect(found(editor("../../Documents")).isEmpty)
        #expect(found(editor("..")).isEmpty)
    }

    @Test func orphansSpareAppleKnownMakersAndInstalledApps() {
        let names = ["com.gone.app", "com.apple.thing", "com.pen.helper", "com.elsewhere.app", "Some Folder", "org.x"]
        let tree = node("/", 10, [node("/h", 10, [node("/h/Library", 10, [
            node("/h/Library/Caches", 10, names.map { node("/h/Library/Caches/" + $0, 1) })])])])
        let orphans = Leftovers(home: "/h", apps: [app("Pen", "com.pen.app")]).orphans(in: tree) { $0 == "com.elsewhere.app" }
        #expect(orphans.map(\.name) == ["com.gone.app"])
    }
}

@Suite struct InsightTests {
    /// The Apps page treats folders named after other apps as theirs, so Legroom's history has to carry its own ID.
    @Test func historyAndUpdatesUseTheAppsOwnID() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: root.appending(path: "Resources/Info.plist")), format: nil)
        let id = try #require((info as? [String: Any])?["CFBundleIdentifier"] as? String)
        #expect(Archive().folder.lastPathComponent == id)
        let updater = try String(contentsOf: root.appending(path: "Sources/Legroom/Updater.swift"), encoding: .utf8)
        #expect(updater.contains("identifier \"\(id)\""))
    }

    @Test func growthNamesTheFolderThatExplainsIt() {
        let mb: Int64 = 1_000_000
        let old = ScanRecord(date: .distantPast, free: 0, sizes: [
            "/": 3000 * mb, "/Users": 3000 * mb, "/Users/docker": 1000 * mb, "/Users/gone": 500 * mb, "/Users/same": 1500 * mb])
        let now = node("/", 3700 * mb, [node("/Users", 3700 * mb, [node("/Users/docker", 2200 * mb), node("/Users/same", 1500 * mb)])])
        #expect(Growth.between(old, now) == [Growth(path: "/Users/docker", before: 1000 * mb, now: 2200 * mb),
                                             Growth(path: "/Users/gone", before: 500 * mb, now: 0)])
    }

    @Test func planPrefersWhatComesBack() {
        func finding(_ id: String, _ action: Rule.Action, _ bytes: Int64) -> Finding {
            Finding(rule: Rule(id: id, title: id, symbol: "", action: action, paths: [], what: "", consequence: ""), nodes: [node("/" + id, bytes)])
        }
        let all = [finding("docker", .manual, 90), finding("vm", .bin, 40), finding("a", .delete, 20), finding("b", .delete, 8), finding("c", .delete, 3)]
        #expect(FreeingPlan(target: 5, findings: all).steps.map(\.id) == ["b"])
        #expect(FreeingPlan(target: 22, findings: all).steps.map(\.id) == ["a", "c"])
        #expect(FreeingPlan(target: 50, findings: all).steps.map(\.id) == ["a", "b", "c", "vm"])
        #expect(FreeingPlan(target: 50, findings: all).alsoConsider.isEmpty)
        #expect(FreeingPlan(target: 500, findings: all).alsoConsider.map(\.id) == ["docker"])
    }

    @Test func theLastScanComesBackAsItWas() throws {
        let home = try TemporaryHome()
        let archive = Archive(folder: URL(fileURLWithPath: home.path + "/last"))
        #expect(archive.lastScan() == nil)
        let file = FileNode(name: "a \"b\".mov", path: "/Users/sam/a \"b\".mov", bytes: 70, isDirectory: false, purgeable: 20)
        let sam = FileNode(name: "sam", path: "/Users/sam", bytes: 90, isDirectory: true, children: [file], purgeable: 20)
        let users = FileNode(name: "Users", path: "/Users", bytes: 90, isDirectory: true, children: [sam, FileNode(name: "x", path: "/Users/x", bytes: 0, isDirectory: true)], purgeable: 20)
        let root = FileNode(name: "Macintosh HD", path: "/", bytes: 100, isDirectory: true, children: [users], purgeable: 20)
        func flat(_ node: FileNode) -> [String] { ["\(node.name)|\(node.path)|\(node.bytes)|\(node.purgeable)|\(node.isDirectory)"] + node.children.flatMap(flat) }
        let date = Date(timeIntervalSince1970: 5)
        try archive.keep(SavedScan(root: root, blocked: ["/private/x"], date: date, hadFullAccess: true, comparedWith: Date(timeIntervalSince1970: 2)))
        let back = try #require(archive.lastScan())
        #expect(flat(back.root) == flat(root) && back.blocked == ["/private/x"] && back.date == date && back.hadFullAccess && back.comparedWith == Date(timeIntervalSince1970: 2))
        // Damaged is the same as none.
        try Data("{".utf8).write(to: URL(fileURLWithPath: home.path + "/last/LastScan.json"))
        #expect(archive.lastScan() == nil)
    }

    @Test func archiveKeepsTheNewestScans() throws {
        let home = try TemporaryHome()
        let archive = Archive(folder: URL(fileURLWithPath: home.path + "/archive"))
        for i in 1...4 { try archive.save(ScanRecord(date: Date(timeIntervalSince1970: Double(i)), free: Int64(i), sizes: [:]), keeping: 2) }
        #expect(archive.records().map(\.free) == [4, 3])
        try archive.add(ClearedItem(title: "one", bytes: 1, toBin: false))
        try archive.add(ClearedItem(title: "two", bytes: 2, toBin: true))
        #expect(archive.clearedItems().map(\.title) == ["two", "one"])
    }

    @Test func guideExplainsFoldersAndTheirParents() {
        #expect(FolderGuide.explanation(for: "/h/.npm/_cacache", home: "/h")?.title == "npm cache")
        #expect(FolderGuide.explanation(for: "/h/.npm/_cacache/x/y", home: "/h")?.title == "Part of npm cache")
        #expect(FolderGuide.explanation(for: "/h/Library", home: "/h") != nil)
        #expect(FolderGuide.explanation(for: "/h/Stuff", home: "/h") == nil)
    }
}

@Suite struct DeveloperToolTests {
    @Test func readsSimulators() throws {
        let json = #"{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4":[{"udid":"39992140-E375-4250-BC26-54B3D5DCA441","name":"iPhone Duo","state":"Shutdown","dataPathSize":5914112000,"isAvailable":true,"lastUsedAt":"2026-12-10T20:09:57Z"}],"com.apple.CoreSimulator.SimRuntime.watchOS-27-2":[{"udid":"x","name":"Watch","state":"Booted"}]}}"#
        let found = try Simulators.parse(Data(json.utf8))
        #expect(found.map(\.system) == ["iOS 27.2", "watchOS 27.2"])
        #expect(found[0].lastUsed != nil && !found[0].isRunning && found[1].isRunning)
        #expect(throws: Tool.Failure.self) { try Simulators.erase("all") }
    }

    @Test func readsDockerAndSnapshots() throws {
        let text = #"{"Active":"1","Reclaimable":"3.1GB (60%)","Size":"5.2GB","TotalCount":"7","Type":"Images"}"# + "\n"
        #expect(try Docker.parse(text) == [DockerUsage(kind: "Images", count: "7", size: "5.2GB", reclaimable: "3.1GB (60%)")])
        #expect(LocalSnapshots.parse("Snapshot dates for disk /:\n2026-12-27-101500\n") == ["2026-12-27-101500"])
        #expect(throws: Tool.Failure.self) { try LocalSnapshots.delete("/") }
    }

    @Test func toolsReportTheirErrors() throws {
        #expect(try Tool.run("/bin/echo", ["hi"]) == "hi\n")
        #expect(throws: Tool.Failure.self) { try Tool.run("/bin/ls", ["/nowhere"]) }
    }

    @Test func findsProjectDependencies() async throws {
        let home = try TemporaryHome()
        try home.file("Projects/site/package.json", bytes: 10)
        try home.file("Projects/site/node_modules/a/node_modules/b/x", bytes: 200_000)
        try home.file("Projects/loose/node_modules/x", bytes: 200_000)
        try home.file(".tool/node_modules/x", bytes: 200_000)
        let tree = try await DiskScanner(root: home.path, displayRoot: home.path, minimumNodeBytes: 1000).scan().root
        #expect(ProjectDependencies.find(in: tree, home: home.path).map(\.path) == [home.path + "/Projects/site/node_modules"])
    }
}

@Suite struct TreemapTests {
    @Test func areasMatchAndNothingOverlaps() {
        let values = [6.0, 6, 4, 3, 2, 2, 1], bounds = CGRect(x: 0, y: 0, width: 600, height: 400)
        let boxes = Treemap.layout(values, in: bounds)
        #expect(boxes.count == values.count)
        for (value, box) in zip(values, boxes) {
            #expect(abs(box.width * box.height - value * 10_000) < 1)
            #expect(bounds.insetBy(dx: -0.01, dy: -0.01).contains(box))
        }
        for (i, a) in boxes.enumerated() {
            for b in boxes.dropFirst(i + 1) { #expect(!a.insetBy(dx: 0.01, dy: 0.01).intersects(b.insetBy(dx: 0.01, dy: 0.01))) }
        }
    }
}
