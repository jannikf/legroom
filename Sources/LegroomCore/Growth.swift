import Foundation

/// The sizes of the larger folders at one moment, small enough to keep.
public struct ScanRecord: Codable, Sendable, Identifiable {
    public let date: Date
    public let free: Int64
    public let sizes: [String: Int64]
    public var id: Date { date }

    public init(date: Date, free: Int64, sizes: [String: Int64]) {
        self.date = date
        self.free = free
        self.sizes = sizes
    }

    public init(root: FileNode, free: Int64, date: Date = .now, minimum: Int64 = 50_000_000) {
        var sizes: [String: Int64] = [:]
        func add(_ node: FileNode) {
            guard node.bytes >= minimum else { return }
            sizes[node.path] = node.bytes
            node.children.forEach(add)
        }
        add(root)
        self.init(date: date, free: free, sizes: sizes)
    }
}

public struct Growth: Sendable, Identifiable, Equatable {
    public let path: String
    public let before: Int64
    public let now: Int64
    public var id: String { path }
    public var change: Int64 { now - before }

    public init(path: String, before: Int64, now: Int64) {
        self.path = path
        self.before = before
        self.now = now
    }

    /// What changed, each named at the folder that explains it best: "Docker", not "Library", and
    /// not a file with a random name six levels further down. No two overlap.
    public static func between(_ old: ScanRecord, _ root: FileNode, minimum: Int64 = 100_000_000) -> [Growth] {
        var result: [Growth] = []
        let oldChildren = Dictionary(grouping: old.sizes.keys) { ($0 as NSString).deletingLastPathComponent }
        func visit(_ node: FileNode, depth: Int) {
            let changed = node.children.map { ($0, $0.bytes - (old.sizes[$0.path] ?? 0)) }
                .filter { abs($0.1) >= minimum }
            // Folders that vanished have no node, only a size in the old record.
            let present = Set(node.children.map(\.path))
            let vanished = (oldChildren[node.path] ?? [])
                .filter { $0 != node.path && !present.contains($0) && old.sizes[$0, default: 0] >= minimum }
                .map { Growth(path: $0, before: old.sizes[$0, default: 0], now: 0) }
            let own = node.bytes - (old.sizes[node.path] ?? 0)
            let explained = changed.reduce(0) { $0 + $1.1 } + vanished.reduce(0) { $0 + $1.change }
            let hasDetail = !changed.isEmpty || !vanished.isEmpty
            if depth > 0, abs(own) >= minimum, !hasDetail || depth >= 6 || abs(own - explained) * 2 > abs(own) {
                result.append(Growth(path: node.path, before: old.sizes[node.path] ?? 0, now: node.bytes))
            } else {
                changed.forEach { visit($0.0, depth: depth + 1) }
                result += vanished
            }
        }
        visit(root, depth: 0)
        return result.sorted { ($0.change, $0.path) > ($1.change, $1.path) }
    }
}

/// Something Legroom cleared.
public struct ClearedItem: Codable, Sendable, Identifiable, Hashable {
    public let id: UUID
    public let date: Date
    public let title: String
    public let bytes: Int64
    public let toBin: Bool

    public init(title: String, bytes: Int64, toBin: Bool, date: Date = .now) {
        id = UUID()
        self.date = date
        self.title = title
        self.bytes = bytes
        self.toBin = toBin
    }
}

/// Past scans and what was cleared, as files in one folder on this Mac.
public struct Archive: Sendable {
    let folder: URL

    public init(folder: URL = URL.applicationSupportDirectory.appending(path: "app.legroom.Legroom")) { self.folder = folder }

    private var scans: URL { folder.appending(path: "Scans") }
    private var cleared: URL { folder.appending(path: "Cleared.json") }

    /// Newest first.
    public func records() -> [ScanRecord] {
        ((try? FileManager.default.contentsOfDirectory(at: scans, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(ScanRecord.self, from: Data(contentsOf: $0)) }
            .sorted { $0.date > $1.date }
    }

    public func save(_ record: ScanRecord, keeping limit: Int = 30) throws {
        try FileManager.default.createDirectory(at: scans, withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: file(for: record.date), options: .atomic)
        for old in records().dropFirst(limit) { try? FileManager.default.removeItem(at: file(for: old.date)) }
    }

    private func file(for date: Date) -> URL {
        scans.appending(path: "\(Int(date.timeIntervalSince1970 * 1000)).json")
    }

    private var tidied: URL { folder.appending(path: "Tidied.json") }

    /// The last tidying that can still be undone.
    public func lastTidy() -> TidyRecord? {
        try? JSONDecoder().decode(TidyRecord.self, from: Data(contentsOf: tidied))
    }

    public func keep(_ record: TidyRecord?) throws {
        guard let record else { try? FileManager.default.removeItem(at: tidied); return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: tidied, options: .atomic)
    }

    public func clearedItems() -> [ClearedItem] {
        (try? JSONDecoder().decode([ClearedItem].self, from: Data(contentsOf: cleared))) ?? []
    }

    public func add(_ item: ClearedItem) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(Array(([item] + clearedItems()).prefix(500))).write(to: cleared, options: .atomic)
    }
}
