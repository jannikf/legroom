import CryptoKit
import Foundation

/// Files with exactly the same contents.
public struct DuplicateGroup: Sendable, Identifiable {
    /// The copy to keep comes first: one that shares its space, then outside Downloads, then the oldest.
    public let files: [UserFile]
    public let id: String

    public init(files: [UserFile], id: String) {
        self.files = files
        self.id = id
    }

    /// What removing all but the first frees.
    public var spare: Int64 { files.dropFirst().reduce(0) { $0 + ($1.sharesItsSpace ? 0 : $1.bytes) } }

    public static func find(in files: [UserFile], home: String) throws -> [DuplicateGroup] {
        // Hard links and clones are the same data on disk, so removing one frees nothing.
        var seen = Set<UInt64>(), clones = Set<UInt64>()
        let distinct = files.filter { file in
            seen.insert(file.inode).inserted && file.clone.map { clones.insert($0).inserted } ?? true
        }
        var groups: [DuplicateGroup] = []
        for sameLength in Dictionary(grouping: distinct, by: \.length).values where sameLength.count > 1 {
            // The beginnings rule most pairs out without reading whole files.
            for alike in try split(sameLength, limit: 65_536).values where alike.count > 1 {
                for (digest, same) in try split(alike, limit: nil) where same.count > 1 {
                    let ordered = same.sorted { a, b in
                        if a.sharesItsSpace != b.sharesItsSpace { return a.sharesItsSpace }
                        let da = a.path.hasPrefix(home + "/Downloads/"), db = b.path.hasPrefix(home + "/Downloads/")
                        return da != db ? db : (a.added, a.path) < (b.added, b.path)
                    }
                    let group = DuplicateGroup(files: ordered, id: digest)
                    if group.spare > 0 { groups.append(group) }
                }
            }
        }
        return groups.sorted { ($0.spare, $0.id) > ($1.spare, $1.id) }
    }

    private static func split(_ files: [UserFile], limit: Int?) throws -> [String: [UserFile]] {
        var result: [String: [UserFile]] = [:]
        for file in files {
            if let digest = try digest(of: file.path, limit: limit) { result[digest, default: []].append(file) }
        }
        return result
    }

    static func digest(of path: String, limit: Int?) throws -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        var hash = SHA256(), left = limit ?? .max
        while left > 0 {
            try Task.checkCancellation()
            let done = try autoreleasepool { () -> Bool in
                guard let data = try handle.read(upToCount: min(left, 4 << 20)), !data.isEmpty else { return true }
                hash.update(data: data)
                left -= data.count
                return false
            }
            if done { break }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Checked right before removing copies: whether at least one that stays is still there,
    /// unchanged since the comparison, and so are the ones that go. A picked folder takes the copies in it along.
    public func isSafe(removing paths: Set<String>) -> Bool {
        func unchanged(_ file: UserFile) -> Bool {
            var info = stat()
            return lstat(file.path, &info) == 0 && info.st_size == file.length
                && TimeInterval(info.st_mtimespec.tv_sec) == file.modified.timeIntervalSince1970
        }
        func goes(_ file: UserFile) -> Bool {
            paths.contains(file.path) || paths.contains { file.path.hasPrefix($0 + "/") }
        }
        return files.contains { !goes($0) && unchanged($0) } && files.filter(goes).allSatisfy(unchanged)
    }
}
