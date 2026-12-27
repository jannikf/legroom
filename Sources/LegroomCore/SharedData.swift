import Foundation

/// What a file's size alone doesn't tell: whether it shares its data, and whether macOS may remove it.
struct FileTraits {
    /// The same for files that are clones of each other. Nil when the file has its data to itself.
    var clone: UInt64?
    /// macOS removes these by itself when space is needed, such as photos that are also in iCloud.
    var isPurgeable = false

    /// `path` is relative to `folder`, an open directory, unless it's absolute.
    init(_ path: String, in folder: Int32 = AT_FDCWD) {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
        request.forkattr = attrgroup_t(ATTR_CMNEXT_CLONEID | ATTR_CMNEXT_EXT_FLAGS | ATTR_CMNEXT_CLONE_REFCNT)
        let options = UInt(FSOPT_NOFOLLOW) | UInt(FSOPT_ATTR_CMN_EXTENDED) | UInt(FSOPT_PACK_INVAL_ATTRS)
        withUnsafeTemporaryAllocation(byteCount: 64, alignment: 8) { buffer in
            guard getattrlistat(folder, path, &request, buffer.baseAddress!, buffer.count, options) == 0 else { return }
            // After the length (4 bytes) and the list of returned attributes (20).
            let id = buffer.loadUnaligned(fromByteOffset: 24, as: UInt64.self)
            let flags = buffer.loadUnaligned(fromByteOffset: 32, as: UInt64.self)
            let clones = buffer.loadUnaligned(fromByteOffset: 40, as: UInt32.self)
            if id != 0, clones > 1 { clone = id }
            isPurgeable = flags & UInt64(EF_IS_PURGEABLE) != 0
        }
    }
}

/// Files that take up the same space on disk: hard links, and clones that haven't changed since.
/// All of them are seen before any is left out, so the same one counts in every scan.
struct SharedData {
    enum Key: Hashable { case hardLink(UInt64), clone(UInt64) }
    struct Copy { let path: String, bytes: Int64, purgeable: Int64 }

    var copies: [Key: [Copy]] = [:]

    /// The tree with every group counted once, at the first path in alphabetical order.
    func countedOnce(in tree: FileNode, minimum: Int64) -> FileNode {
        var surplus: [String: (bytes: Int64, purgeable: Int64)] = [:]
        for group in copies.values where group.count > 1 {
            for copy in group.sorted(by: { $0.path < $1.path }).dropFirst() {
                var path = copy.path
                while true {
                    surplus[path, default: (0, 0)].bytes += copy.bytes
                    surplus[path, default: (0, 0)].purgeable += copy.purgeable
                    if path == tree.path || path == "/" || path.isEmpty { break }
                    path = (path as NSString).deletingLastPathComponent
                }
            }
        }
        func corrected(_ node: FileNode) -> FileNode {
            guard let extra = surplus[node.path] else { return node }
            return FileNode(name: node.name, path: node.path, bytes: max(0, node.bytes - extra.bytes),
                            isDirectory: node.isDirectory,
                            children: node.children.map(corrected).filter { $0.bytes >= max(1, minimum) },
                            purgeable: max(0, node.purgeable - extra.purgeable))
        }
        return surplus.isEmpty ? tree : corrected(tree)
    }
}
