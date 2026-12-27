import Foundation

/// What macOS itself says about the disk, to hold the scan up against.
public struct VolumeUsage: Sendable, Equatable {
    public let total: Int64
    public let free: Int64
    /// Used by the volume with your files, apps and data. The rest of what's used is macOS.
    public let dataUsed: Int64

    public init(total: Int64, free: Int64, dataUsed: Int64) {
        self.total = total
        self.free = free
        self.dataUsed = dataUsed
    }

    public var systemUsed: Int64 { max(0, total - free - dataUsed) }

    /// Space macOS counts as used but clears by itself when something needs it.
    public static func purgeable() -> Int64 {
        let values = try? URL(fileURLWithPath: DiskScanner.dataVolume)
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        guard let important = values?.volumeAvailableCapacityForImportantUsage, let plain = values?.volumeAvailableCapacity else { return 0 }
        return max(0, important - Int64(plain))
    }

    public static func current(path: String = DiskScanner.dataVolume) throws -> VolumeUsage {
        var info = statfs()
        guard statfs(path, &info) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        let block = Int64(info.f_bsize)
        let total = Int64(info.f_blocks) * block, free = Int64(info.f_bavail) * block

        // statfs can't tell the volumes that share an APFS disk apart; this attribute can.
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_SPACEUSED)
        var buffer = [UInt8](repeating: 0, count: 64)
        let status = getattrlist(path, &request, &buffer, buffer.count, 0)
        let used = status == 0
            ? buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: Int64.self) }
            : total - free
        return VolumeUsage(total: total, free: free, dataUsed: used)
    }
}
