import Foundation

/// The whole disk in a handful of parts that don't overlap and add up to its size.
public struct Breakdown: Sendable, Equatable {
    public enum Part: String, CaseIterable, Sendable, Identifiable {
        case photos, applications, files, appData, developer, system, unread, free
        public var id: String { rawValue }
    }

    public let bytes: [Part: Int64]
    public subscript(part: Part) -> Int64 { bytes[part] ?? 0 }

    public init(scan: ScanResult, usage: VolumeUsage, home: String) {
        let root = scan.root
        func size(_ path: String) -> Int64 { root.matches(for: path).reduce(0) { $0 + $1.bytes } }

        let photos = size(home + "/Pictures/*.photoslibrary")
        let library = size(home + "/Library")
        let homeDeveloper = size(home + "/Library/Developer")
        let applications = size("/Applications") + size(home + "/Applications")
        let developer = homeDeveloper + size("/Library/Developer")
            + size("/System/Library/AssetsV2/com_apple_MobileAsset_*SimulatorRuntime")
        let files = max(0, size("/Users") - photos - library - size(home + "/Applications"))
        let appData = max(0, library - homeDeveloper)
        let known = photos + applications + developer + files + appData
        let otherOnDisk = max(0, root.bytes - known)
        // Cloned files are counted more than once, so a scan can also come out above what's used.
        let unread = max(0, usage.dataUsed - root.bytes)

        bytes = [.photos: photos, .applications: applications, .files: files, .appData: appData,
                 .developer: developer, .system: otherOnDisk + usage.systemUsed, .unread: unread, .free: usage.free]
    }
}
