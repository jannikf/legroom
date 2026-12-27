import Foundation
import Synchronization

/// How far a scan has got. Written from many threads, read by the interface.
public final class ScanProgress: Sendable {
    private let fileCount = Atomic<Int>(0)
    private let byteCount = Atomic<Int64>(0)

    public init() {}
    public var files: Int { fileCount.load(ordering: .relaxed) }
    public var bytes: Int64 { byteCount.load(ordering: .relaxed) }

    func add(files: Int, bytes: Int64) {
        fileCount.add(files, ordering: .relaxed)
        byteCount.add(bytes, ordering: .relaxed)
    }
}

public struct ScanResult: Sendable {
    public let root: FileNode
    /// Folders macOS wouldn't let us read. Their size is unknown, and the interface says so.
    public let blocked: [String]

    public init(root: FileNode, blocked: [String]) {
        self.root = root
        self.blocked = blocked
    }
}

/// Measures a folder tree by the space it takes on disk, not by file length: a sparse disk image
/// counts for what it uses, and a file that only exists in iCloud counts for nothing.
///
/// It stays on one volume, never follows symlinks and counts a hard-linked file once. Files that
/// share data through APFS cloning are counted in full each, as macOS doesn't tell them apart.
public struct DiskScanner: Sendable {
    /// Where all of a Mac's own files live. Starting here covers every folder exactly once.
    public static let dataVolume = "/System/Volumes/Data"

    let root: String
    let displayRoot: String
    let minimumNodeBytes: Int64
    /// Folders above this depth are read side by side.
    private let parallelDepth = 6

    public init(root: String = DiskScanner.dataVolume, displayRoot: String = "/", minimumNodeBytes: Int64 = 10_000_000) {
        self.root = root
        self.displayRoot = displayRoot
        self.minimumNodeBytes = minimumNodeBytes
    }

    private final class Shared: Sendable {
        struct FileID: Hashable { let device: Int32, inode: UInt64 }
        let device: Int32
        let progress: ScanProgress
        let blocked = Mutex<[String]>([])
        let hardLinks = Mutex<Set<FileID>>([])

        init(device: Int32, progress: ScanProgress) {
            self.device = device
            self.progress = progress
        }

        func isFirstSighting(_ info: stat) -> Bool {
            hardLinks.withLock { $0.insert(FileID(device: info.st_dev, inode: info.st_ino)).inserted }
        }
    }

    private struct Listing {
        var bytes: Int64 = 0
        var largeFiles: [FileNode] = []
        var folders: [String] = []
    }

    public func scan(progress: ScanProgress = ScanProgress()) async throws -> ScanResult {
        // Looking must never download anything from iCloud.
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS,
                       IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        var info = stat()
        guard lstat(root, &info) == 0 else { throw CocoaError(.fileReadNoSuchFile) }
        let shared = Shared(device: info.st_dev, progress: progress)
        let name = displayRoot == "/" ? "Macintosh HD" : (displayRoot as NSString).lastPathComponent
        let tree = try await measure(root, shown: displayRoot, name: name, depth: 0, shared)
        return ScanResult(root: tree, blocked: shared.blocked.withLock { $0.sorted() })
    }

    private func measure(_ path: String, shown: String, name: String, depth: Int, _ shared: Shared) async throws -> FileNode {
        guard depth < parallelDepth else { return try measureSerially(path, shown: shown, name: name, shared) }
        let listing = try list(path, shown: shown, shared)
        var bytes = listing.bytes
        var children = listing.largeFiles
        try await withThrowingTaskGroup(of: FileNode.self) { group in
            for folder in listing.folders {
                group.addTask {
                    try await measure(path + "/" + folder, shown: join(shown, folder), name: folder, depth: depth + 1, shared)
                }
            }
            for try await node in group {
                bytes += node.bytes
                if node.bytes >= minimumNodeBytes { children.append(node) }
            }
        }
        return FileNode(name: name, path: shown, bytes: bytes, isDirectory: true, children: children)
    }

    private func measureSerially(_ path: String, shown: String, name: String, _ shared: Shared) throws -> FileNode {
        let listing = try list(path, shown: shown, shared)
        var bytes = listing.bytes
        var children = listing.largeFiles
        for folder in listing.folders {
            let node = try measureSerially(path + "/" + folder, shown: join(shown, folder), name: folder, shared)
            bytes += node.bytes
            if node.bytes >= minimumNodeBytes { children.append(node) }
        }
        return FileNode(name: name, path: shown, bytes: bytes, isDirectory: true, children: children)
    }

    /// Reads one folder. It's closed again before its subfolders are read, so a deep tree
    /// doesn't run out of file descriptors.
    private func list(_ path: String, shown: String, _ shared: Shared) throws -> Listing {
        try Task.checkCancellation()
        var result = Listing()
        guard let directory = opendir(path) else {
            if errno == EPERM || errno == EACCES { shared.blocked.withLock { $0.append(shown) } }
            return result
        }
        defer { closedir(directory) }
        let descriptor = dirfd(directory)
        var files = 0
        while let entry = readdir(directory) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            var info = stat()
            guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0, info.st_dev == shared.device else { continue }
            if info.st_mode & S_IFMT == S_IFDIR {
                // A folder whose contents are only in the cloud takes no space here.
                if info.st_flags & UInt32(SF_DATALESS) == 0 { result.folders.append(name) }
                continue
            }
            files += 1
            if info.st_mode & S_IFMT == S_IFREG, info.st_nlink > 1, !shared.isFirstSighting(info) { continue }
            let bytes = Int64(info.st_blocks) * 512
            result.bytes += bytes
            if bytes >= minimumNodeBytes {
                result.largeFiles.append(FileNode(name: name, path: join(shown, name), bytes: bytes, isDirectory: false))
            }
        }
        shared.progress.add(files: files, bytes: result.bytes)
        return result
    }

    private func join(_ parent: String, _ name: String) -> String {
        parent.hasSuffix("/") ? parent + name : parent + "/" + name
    }
}
