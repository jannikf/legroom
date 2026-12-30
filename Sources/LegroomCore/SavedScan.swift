import Foundation

/// The last scan as it was shown, so it's there again when Legroom opens.
public struct SavedScan: Sendable {
    public let root: FileNode
    public let blocked: [String]
    public let date: Date
    /// Without Full Disk Access a lot is missing, so once it's on the scan is worth repeating.
    public let hadFullAccess: Bool
    /// The earlier scan it was compared with.
    public let comparedWith: Date?

    public init(root: FileNode, blocked: [String], date: Date, hadFullAccess: Bool, comparedWith: Date?) {
        self.root = root
        self.blocked = blocked
        self.date = date
        self.hadFullAccess = hadFullAccess
        self.comparedWith = comparedWith
    }

    /// Paths follow from the names, so they aren't written.
    private struct Node: Codable {
        let n: String, b: Int64
        var p: Int64?, c: [Node]?

        init(_ node: FileNode) {
            n = node.name
            b = node.bytes
            p = node.purgeable == 0 ? nil : node.purgeable
            c = node.isDirectory ? node.children.map(Node.init) : nil
        }

        func tree(at path: String) -> FileNode {
            FileNode(name: n, path: path, bytes: b, isDirectory: c != nil,
                     children: (c ?? []).map { $0.tree(at: path == "/" ? "/" + $0.n : path + "/" + $0.n) }, purgeable: p ?? 0)
        }
    }
    private struct File: Codable {
        var version = 1
        let path: String, root: Node, blocked: [String], date: Date, hadFullAccess: Bool, comparedWith: Date?
    }

    func encoded() throws -> Data {
        try JSONEncoder().encode(File(path: root.path, root: Node(root), blocked: blocked, date: date, hadFullAccess: hadFullAccess, comparedWith: comparedWith))
    }

    init?(_ data: Data) {
        guard let file = try? JSONDecoder().decode(File.self, from: data), file.version == 1 else { return nil }
        self.init(root: file.root.tree(at: file.path), blocked: file.blocked, date: file.date, hadFullAccess: file.hadFullAccess, comparedWith: file.comparedWith)
    }
}

extension Archive {
    private var last: URL { folder.appending(path: "LastScan.json") }

    public func lastScan() -> SavedScan? { (try? Data(contentsOf: last)).flatMap(SavedScan.init) }

    public func keep(_ scan: SavedScan) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try scan.encoded().write(to: last, options: .atomic)
    }
}
