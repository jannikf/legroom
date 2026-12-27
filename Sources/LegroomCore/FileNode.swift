import Foundation

/// A folder or large file, with the space it takes on disk. Small items are counted in their
/// parent's size but don't get a node of their own, which keeps the tree light.
public final class FileNode: Sendable, Identifiable {
    public let name: String
    /// The path as people know it: `/Users/…`, not `/System/Volumes/Data/Users/…`.
    public let path: String
    public let bytes: Int64
    /// The part of `bytes` macOS removes by itself when something needs the room.
    public let purgeable: Int64
    public let isDirectory: Bool
    /// Largest first.
    public let children: [FileNode]

    public var id: String { path }

    public init(name: String, path: String, bytes: Int64, isDirectory: Bool, children: [FileNode] = [], purgeable: Int64 = 0) {
        self.name = name
        self.path = path
        self.bytes = bytes
        self.isDirectory = isDirectory
        self.purgeable = purgeable
        self.children = children.sorted { $0.bytes > $1.bytes }
    }

    /// What's in this folder that was too small to list.
    public var smallItemsBytes: Int64 { max(0, bytes - children.reduce(0) { $0 + $1.bytes }) }

    /// The node at a path, if it was large enough to be listed.
    public func node(at path: String) -> FileNode? {
        matches(for: path).first
    }

    /// All nodes matching a path whose components may contain `*`.
    public func matches(for pattern: String) -> [FileNode] {
        guard let rest = PathPattern.components(of: pattern, below: self.path) else { return [] }
        return rest.reduce([self]) { nodes, component in
            nodes.flatMap { $0.children.filter { PathPattern.matches($0.name, component) } }
        }
    }

    /// The same tree with one item's size changed, or with it gone (`nil`), and every folder
    /// above it adjusted. Saves a full scan after clearing something.
    public func updating(_ target: String, with replacement: FileNode?) -> FileNode {
        guard let rest = PathPattern.components(of: target, below: path), !rest.isEmpty,
              let index = children.firstIndex(where: { $0.name == rest[0] }) else { return self }
        let old = children[index]
        let new = rest.count == 1 ? replacement : old.updating(target, with: replacement)
        var changed = children
        if let new { changed[index] = new } else { changed.remove(at: index) }
        return FileNode(name: name, path: path, bytes: max(0, bytes - old.bytes + (new?.bytes ?? 0)),
                        isDirectory: isDirectory, children: changed,
                        purgeable: max(0, purgeable - old.purgeable + (new?.purgeable ?? 0)))
    }
}

/// Paths where a component may contain `*`, which never reaches past a `/`.
public enum PathPattern {
    static func components(of path: String, below root: String) -> [String]? {
        let whole = path.split(separator: "/").map(String.init)
        let base = root.split(separator: "/").map(String.init)
        guard whole.starts(with: base) else { return nil }
        return Array(whole.dropFirst(base.count))
    }

    static func matches(_ name: String, _ pattern: String) -> Bool {
        pattern.contains("*") ? fnmatch(pattern, name, 0) == 0 : name == pattern
    }

    public static func matches(path: String, pattern: String) -> Bool {
        let a = path.split(separator: "/").map(String.init), b = pattern.split(separator: "/").map(String.init)
        return a.count == b.count && zip(a, b).allSatisfy { matches($0, $1) }
    }
}
