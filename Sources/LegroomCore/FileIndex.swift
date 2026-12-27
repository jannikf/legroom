import CoreServices
import Foundation

/// A file of the user's own, as opposed to one that belongs to an app or a tool.
public struct UserFile: Sendable, Identifiable, Hashable {
    public let path: String
    /// Space on disk.
    public let bytes: Int64
    /// Length of the contents, which is what has to match for two files to be the same.
    public let length: Int64
    public let modified: Date
    public let added: Date
    let inode: UInt64
    /// The same for files that are clones of each other; nil when it has its data to itself.
    let clone: UInt64?
    /// Removing it frees nothing while its clones are there.
    public var sharesItsSpace: Bool { clone != nil }

    public init(path: String, bytes: Int64, length: Int64, modified: Date, added: Date, inode: UInt64, clone: UInt64? = nil) {
        self.path = path
        self.bytes = bytes
        self.length = length
        self.modified = modified
        self.added = added
        self.inode = inode
        self.clone = clone
    }

    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }

    /// When it was last opened as far as macOS knows, or else when it arrived or last changed.
    public var lastUsed: Date {
        let item = MDItemCreate(nil, path as CFString)
        let opened = item.flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) } as? Date
        return max(opened ?? .distantPast, max(modified, added))
    }
}

/// Lists the user's own files. Hidden folders, ~/Library, projects' dependencies and the insides
/// of apps and libraries are left out: files there only make sense together.
public struct FileIndex: Sendable {
    let home: String
    private static let skipped: Set<String> = ["node_modules", "Pods", "DerivedData", "venv", "target", "build", "vendor"]

    public init(home: String = NSHomeDirectory()) { self.home = home }

    /// `includingRepositories: false` also leaves out folders under version control, where
    /// pictures are usually part of the work.
    public func files(atLeast minimum: Int64, includingRepositories: Bool = true) throws -> [UserFile] {
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS,
                       IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let walk = FileManager.default.enumerator(
            at: URL(fileURLWithPath: home), includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true }) else { return [] }
        var files: [UserFile] = []
        while let url = walk.nextObject() as? URL {
            if files.count % 256 == 0 { try Task.checkCancellation() }
            var info = stat()
            guard lstat(url.path, &info) == 0 else { continue }
            if info.st_mode & S_IFMT == S_IFDIR {
                if url.path == home + "/Library" || Self.skipped.contains(url.lastPathComponent)
                    || info.st_flags & UInt32(SF_DATALESS) != 0
                    || (!includingRepositories && FileManager.default.fileExists(atPath: url.path + "/.git")) { walk.skipDescendants() }
                continue
            }
            let bytes = Int64(info.st_blocks) * 512
            guard info.st_mode & S_IFMT == S_IFREG, bytes >= minimum, info.st_flags & UInt32(SF_DATALESS) == 0 else { continue }
            files.append(UserFile(path: url.path, bytes: bytes, length: info.st_size,
                                  modified: Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)),
                                  added: Date(timeIntervalSince1970: TimeInterval(info.st_birthtimespec.tv_sec)),
                                  inode: info.st_ino, clone: FileTraits(url.path).clone))
        }
        return files.sorted { $0.bytes > $1.bytes }
    }
}

/// A large file with the reason it's worth a look.
public struct LargeFile: Sendable, Identifiable, Hashable {
    public let file: UserFile
    public let lastUsed: Date
    /// An installer or archive left in Downloads for over a month.
    public let isForgottenDownload: Bool
    public var id: String { file.id }

    public init(file: UserFile, lastUsed: Date, isForgottenDownload: Bool) {
        self.file = file
        self.lastUsed = lastUsed
        self.isForgottenDownload = isForgottenDownload
    }

    public static func find(in files: [UserFile], home: String, now: Date = .now) -> [LargeFile] {
        let installers: Set<String> = ["dmg", "pkg", "iso", "xip", "zip"]
        return files.compactMap { file in
            let inDownloads = file.path.hasPrefix(home + "/Downloads/")
            let isInstaller = installers.contains((file.path as NSString).pathExtension.lowercased())
            guard file.bytes >= 100_000_000 || (inDownloads && isInstaller && file.bytes >= 5_000_000) else { return nil }
            let used = file.lastUsed
            return LargeFile(file: file, lastUsed: used,
                             isForgottenDownload: inDownloads && isInstaller && now.timeIntervalSince(used) > 30 * 86_400)
        }
    }
}
