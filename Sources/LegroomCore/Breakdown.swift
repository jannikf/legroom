import Foundation

/// The whole disk in a handful of parts that don't overlap and add up to its size.
public struct Breakdown: Sendable, Equatable {
    public enum Part: String, CaseIterable, Sendable, Identifiable {
        case photos, applications, files, appData, developer, system, unread, purgeable, free
        public var id: String { rawValue }
    }

    public let bytes: [Part: Int64]
    /// Photos and videos that are also in iCloud, which macOS removes from this Mac when it needs the room.
    public let purgeablePhotos: Int64
    public subscript(part: Part) -> Int64 { bytes[part] ?? 0 }

    public init(scan: ScanResult, usage: VolumeUsage, home: String) {
        let root = scan.root
        // Space macOS clears by itself is a part of its own, so every other part is what stays.
        let share = root.purgeable > 0 ? min(1, Double(usage.purgeable) / Double(root.purgeable)) : 0
        func clearable(_ node: FileNode) -> Int64 { Int64(Double(node.purgeable) * share) }
        func size(_ path: String) -> Int64 { root.matches(for: path).reduce(0) { $0 + $1.bytes - clearable($1) } }

        let photos = size(home + "/Pictures/*.photoslibrary")
        let library = size(home + "/Library")
        let homeDeveloper = size(home + "/Library/Developer")
        let applications = size("/Applications") + size(home + "/Applications")
        let developer = homeDeveloper + size("/Library/Developer")
            + size("/System/Library/AssetsV2/com_apple_MobileAsset_*SimulatorRuntime")
        let files = max(0, size("/Users") - photos - library - size(home + "/Applications"))
        let appData = max(0, library - homeDeveloper)
        let known = photos + applications + developer + files + appData
        var system = max(0, root.bytes - clearable(root) - known) + usage.systemUsed
        // Changed clones count in full, so a scan can also come out above what's used.
        var unread = max(0, usage.dataUsed - root.bytes)
        // Clearable space the scan didn't come across is in snapshots or folders it can't read.
        let unseen = max(0, usage.purgeable - clearable(root)), hidden = min(unread, unseen)
        unread -= hidden
        system = max(0, system - (unseen - hidden))
        purgeablePhotos = root.matches(for: home + "/Pictures/*.photoslibrary").reduce(0) { $0 + clearable($1) }

        bytes = [.photos: photos, .applications: applications, .files: files, .appData: appData,
                 .developer: developer, .system: system, .unread: unread, .purgeable: usage.purgeable, .free: usage.free]
    }
}
