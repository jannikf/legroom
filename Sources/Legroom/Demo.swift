import AppKit
import LegroomCore

/// A made-up disk (`-LegroomDemo YES`), so screenshots never show anyone's real files.
enum Demo {
    static func make(home: String) -> (scan: ScanResult, usage: VolumeUsage) {
        let cramped = UserDefaults.standard.bool(forKey: "LegroomCramped")
        let sizes: [(String, Double)] = [
            ("/Applications/Xcode.app", 11), ("/Applications/Final Cut Pro.app", 6.2), ("/Applications/Figma.app", 0.9),
            (home + "/Pictures/Photos Library.photoslibrary", 118),
            (home + "/Movies/Summer film", cramped ? 141 : 21), (home + "/Documents/Archive", 9.4), (home + "/Downloads/Installers", 7.7),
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
            return FileNode(name: path == "/" ? "Macintosh HD" : (path as NSString).lastPathComponent,
                            path: path, bytes: bytes, isDirectory: true, children: children)
        }
        let root = build("/", sizes.map { ($0.0.split(separator: "/").map(String.init), $0.1) })
        return (ScanResult(root: root, blocked: [home + "/Library/Calendars", home + "/Library/Mail"]),
                VolumeUsage(total: 494_000_000_000, free: cramped ? 21_000_000_000 : 141_000_000_000, dataUsed: root.bytes + 9_000_000_000))
    }

    /// `-LegroomDemo YES -LegroomSnapshot file.png` saves the window as an image and quits.
    @MainActor static func snapshotIfAsked() {
        guard CommandLine.arguments.contains("-LegroomDemo"),
              let file = UserDefaults.standard.string(forKey: "LegroomSnapshot") else { return }
        if UserDefaults.standard.bool(forKey: "LegroomDark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        let compact = UserDefaults.standard.bool(forKey: "LegroomCompact")
        NSApp.windows.first(where: \.isVisible)?.setContentSize(compact ? NSSize(width: 820, height: 560) : NSSize(width: 1080, height: 800))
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
