import AppKit
import LegroomCore

/// A made-up disk (`-LegroomDemo YES`), so screenshots never show anyone's real files.
enum Demo {
    static func make(home: String) -> (scan: ScanResult, usage: VolumeUsage) {
        let sizes: [(String, Double)] = [
            ("/Applications/Xcode.app", 11), ("/Applications/Final Cut Pro.app", 6.2), ("/Applications/Figma.app", 0.9),
            (home + "/Pictures/Photos Library.photoslibrary", 118),
            (home + "/Movies/Summer film", 21), (home + "/Documents/Archive", 9.4), (home + "/Downloads/Installers", 7.7),
            (home + "/.npm/_cacache", 6.8), (home + "/.lmstudio/models", 14.2),
            (home + "/Library/Developer/Xcode/DerivedData", 12.6), (home + "/Library/Developer/CoreSimulator/Devices", 24.1),
            (home + "/Library/Developer/Xcode/iOS DeviceSupport", 7.2),
            (home + "/Library/Containers/com.docker.docker", 28.4), (home + "/Library/Caches/Google/Chrome", 3.1),
            (home + "/Library/Caches/com.spotify.client", 2.4), (home + "/Library/Caches/Homebrew", 1.6),
            (home + "/Library/Messages", 5.3), (home + "/Library/Application Support/Notes", 12),
            ("/Library/Audio", 8.8), ("/private/var", 7.1),
        ]
        func build(_ path: String, _ items: [([String], Double)]) -> FileNode {
            let groups = Dictionary(grouping: items.filter { !$0.0.isEmpty }, by: { $0.0[0] })
            let children = groups.map { name, below in
                build(path == "/" ? "/" + name : path + "/" + name, below.map { (Array($0.0.dropFirst()), $0.1) })
            }
            let bytes = Int64(items.reduce(0) { $0 + $1.1 } * 1e9)
            let inCloud = Int64(items.reduce(0) { $0 + ($1.1 == 118 ? 41 : 0) } * 1e9)
            return FileNode(name: path == "/" ? "Macintosh HD" : (path as NSString).lastPathComponent,
                            path: path, bytes: bytes, isDirectory: true, children: children, purgeable: inCloud)
        }
        let root = build("/", sizes.map { ($0.0.split(separator: "/").map(String.init), $0.1) })
        return (ScanResult(root: root, blocked: [home + "/Library/Calendars", home + "/Library/Mail"]),
                VolumeUsage(total: 494_000_000_000, free: 120_000_000_000, dataUsed: root.bytes + 9_000_000_000, purgeable: 45_000_000_000))
    }

    @MainActor static func fill(_ model: AppModel) {
        let home = model.home
        func ago(_ days: Double) -> Date { .now.addingTimeInterval(-days * 86_400) }
        func file(_ path: String, _ gb: Double, _ days: Double) -> UserFile {
            let bytes = Int64(gb * 1e9)
            return UserFile(path: home + "/" + path, bytes: bytes, length: bytes, modified: ago(days), added: ago(days), inode: 0)
        }
        func app(_ name: String, _ gb: Double, _ days: Double) -> InstalledApp {
            InstalledApp(path: "/Applications/\(name).app", name: name, bundleID: "com.example.\(name)", bytes: Int64(gb * 1e9), lastUsed: ago(days))
        }
        model.largeFiles = .loaded([
            LargeFile(file: file("Movies/Summer film/Day 1.mov", 9.8, 420), lastUsed: ago(400), isForgottenDownload: false),
            LargeFile(file: file("Documents/Archive/Old laptop.zip", 6.1, 800), lastUsed: ago(790), isForgottenDownload: false),
            LargeFile(file: file("Downloads/Installers/Affinity.dmg", 1.2, 95), lastUsed: ago(95), isForgottenDownload: true),
        ])
        model.duplicates = .loaded([DuplicateGroup(files: [file("Movies/Summer film/Day 2.mov", 4.2, 400), file("Downloads/Day 2.mov", 4.2, 390)], id: "1"),
                                    DuplicateGroup(files: [file("Documents/Talk.key", 0.6, 90), file("Desktop/Talk copy.key", 0.6, 80), file("Downloads/Talk.key", 0.6, 70)], id: "2")])
        model.similar = .loaded([])
        model.apps = .loaded(AppsPageData(apps: [app("Xcode", 11, 1), app("Final Cut Pro", 6.2, 210), app("Figma", 0.9, 3)],
                                          orphans: [FileNode(name: "com.oldgame.launcher", path: home + "/Library/Application Support/com.oldgame.launcher", bytes: 3_400_000_000, isDirectory: true)]))
        model.developer = .loaded(DeveloperPageData(
            simulators: [Simulator(id: "1", name: "iPhone 18 Pro", system: "iOS 27.2", bytes: 9_400_000_000, isRunning: false, isAvailable: true, lastUsed: ago(2)),
                         Simulator(id: "2", name: "iPad Air 13-inch (M4)", system: "iOS 27.2", bytes: 6_100_000_000, isRunning: false, isAvailable: true, lastUsed: ago(64))],
            projects: [ProjectDependencies(path: home + "/Projects/old-website/node_modules", bytes: 1_400_000_000, lastWorkedOn: ago(230)),
                       ProjectDependencies(path: home + "/Projects/shop/node_modules", bytes: 900_000_000, lastWorkedOn: ago(4))],
            docker: [DockerUsage(kind: "Images", count: "14", size: "18.2GB", reclaimable: "11.4GB (62%)"),
                     DockerUsage(kind: "Local Volumes", count: "3", size: "4.1GB", reclaimable: "0B (0%)"),
                     DockerUsage(kind: "Build Cache", count: "88", size: "5.9GB", reclaimable: "5.9GB")]))
        model.records = [ScanRecord(date: ago(7), free: 0, sizes: [:])]
        model.comparedWith = model.records[0].date
        model.growth = [Growth(path: home + "/Library/Containers/com.docker.docker", before: 19_200_000_000, now: 28_400_000_000),
                        Growth(path: home + "/Library/Developer/Xcode/DerivedData", before: 8_900_000_000, now: 12_600_000_000),
                        Growth(path: home + "/Downloads", before: 9_900_000_000, now: 7_700_000_000)]
        model.cleared = [ClearedItem(title: "npm cache", bytes: 5_100_000_000, toBin: false, date: ago(7)),
                         ClearedItem(title: "Old Game", bytes: 8_700_000_000, toBin: true, date: ago(20))]
        if UserDefaults.standard.bool(forKey: "LegroomCollect") {
            model.collected = [CollectedItem(path: home + "/Downloads/Day 2.mov", bytes: 4_200_000_000)]
        }
    }

    /// `-LegroomDemo YES -LegroomSnapshot file.png` saves the window as an image and quits.
    @MainActor static func snapshotIfAsked() {
        guard CommandLine.arguments.contains("-LegroomDemo"),
              let file = UserDefaults.standard.string(forKey: "LegroomSnapshot") else { return }
        if UserDefaults.standard.bool(forKey: "LegroomDark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        Task {
            try? await Task.sleep(for: .seconds(2))
            if let view = NSApp.windows.first(where: \.isVisible)?.contentView?.superview,
               let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: image)
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
            }
            NSApp.terminate(nil)
        }
    }
}
