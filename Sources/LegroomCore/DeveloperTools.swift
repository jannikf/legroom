import Foundation

public enum Tool {
    public struct Failure: LocalizedError {
        public let message: String
        public var errorDescription: String? { message }
    }

    /// Runs a command and returns what it prints. Blocks, so never call it from the main thread.
    public static func run(_ path: String, _ arguments: [String]) throws -> String {
        let process = Process(), output = Pipe()
        let errors = FileManager.default.temporaryDirectory.appending(path: "legroom-" + UUID().uuidString)
        FileManager.default.createFile(atPath: errors.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: errors) }
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        // To a file: a second pipe left unread could fill up and stall the command.
        process.standardError = try FileHandle(forWritingTo: errors)
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let text = (try? String(contentsOf: errors, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw Failure(message: text.isEmpty ? "\((path as NSString).lastPathComponent) stopped with an error." : text)
        }
        return String(decoding: data, as: UTF8.self)
    }
}

// MARK: Simulators

public struct Simulator: Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let system: String
    public let bytes: Int64
    public let isRunning: Bool
    public let isAvailable: Bool
    public let lastUsed: Date?

    public init(id: String, name: String, system: String, bytes: Int64, isRunning: Bool, isAvailable: Bool, lastUsed: Date?) {
        self.id = id
        self.name = name
        self.system = system
        self.bytes = bytes
        self.isRunning = isRunning
        self.isAvailable = isAvailable
        self.lastUsed = lastUsed
    }
}

public enum Simulators {
    /// Asking for simctl without Xcode makes macOS offer to install developer tools, so look first.
    public static var isAvailable: Bool {
        guard let path = try? Tool.run("/usr/bin/xcode-select", ["-p"]).trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return FileManager.default.isExecutableFile(atPath: path + "/usr/bin/simctl")
    }

    public static func list() throws -> [Simulator] {
        try parse(Data(Tool.run("/usr/bin/xcrun", ["simctl", "list", "devices", "-j"]).utf8))
    }

    static func parse(_ data: Data) throws -> [Simulator] {
        struct Device: Decodable {
            let udid, name, state: String
            let dataPathSize: Int64?
            let isAvailable: Bool?
            let lastUsedAt, lastBootedAt: Date?
        }
        struct Response: Decodable { let devices: [String: [Device]] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Response.self, from: data).devices.flatMap { runtime, devices in
            devices.map {
                Simulator(id: $0.udid, name: $0.name, system: system(runtime), bytes: $0.dataPathSize ?? 0,
                          isRunning: $0.state != "Shutdown", isAvailable: $0.isAvailable ?? true,
                          lastUsed: $0.lastUsedAt ?? $0.lastBootedAt)
            }
        }
        .sorted { ($0.bytes, $0.id) > ($1.bytes, $1.id) }
    }

    /// "iOS 27.2" for "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4".
    static func system(_ runtime: String) -> String {
        let parts = runtime.split(separator: ".").last?.split(separator: "-") ?? []
        guard let name = parts.first else { return runtime }
        return name + " " + parts.dropFirst().prefix { Int($0) != nil }.joined(separator: ".")
    }

    /// Back to how it was when new. The device itself stays.
    public static func erase(_ id: String) throws {
        guard UUID(uuidString: id) != nil else { throw Tool.Failure(message: "Not a simulator.") }
        _ = try Tool.run("/usr/bin/xcrun", ["simctl", "erase", id])
    }
}

// MARK: Docker

public struct DockerUsage: Sendable, Identifiable, Hashable {
    /// As Docker names it: Images, Containers, Local Volumes, Build Cache.
    public let kind: String
    public let count: String
    public let size: String
    public let reclaimable: String
    public var id: String { kind }

    public init(kind: String, count: String, size: String, reclaimable: String) {
        self.kind = kind
        self.count = count
        self.size = size
        self.reclaimable = reclaimable
    }
}

public enum Docker {
    public enum Prune: Sendable { case images, buildCache }

    static let path = ["/usr/local/bin/docker", "/opt/homebrew/bin/docker", NSHomeDirectory() + "/.docker/bin/docker"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }
    public static var isInstalled: Bool { path != nil }

    /// Fails when Docker isn't running.
    public static func usage() throws -> [DockerUsage] {
        guard let path else { return [] }
        return try parse(Tool.run(path, ["system", "df", "--format", "{{json .}}"]))
    }

    static func parse(_ text: String) throws -> [DockerUsage] {
        struct Line: Decodable { let `Type`, TotalCount, Size, Reclaimable: String }
        return try text.split(separator: "\n").map {
            let line = try JSONDecoder().decode(Line.self, from: Data($0.utf8))
            return DockerUsage(kind: line.Type, count: line.TotalCount, size: line.Size, reclaimable: line.Reclaimable)
        }
    }

    /// Volumes are never pruned here: they're where databases live.
    public static func prune(_ what: Prune) throws {
        guard let path else { return }
        switch what {
        case .images: _ = try Tool.run(path, ["image", "prune", "--all", "--force"])
        case .buildCache: _ = try Tool.run(path, ["builder", "prune", "--all", "--force"])
        }
    }
}

// MARK: Projects

/// Dependencies of a JavaScript project, which `npm install` brings back.
public struct ProjectDependencies: Sendable, Identifiable, Hashable {
    public let path: String
    public let bytes: Int64
    /// When something in the project itself last changed.
    public let lastWorkedOn: Date
    public var id: String { path }

    public init(path: String, bytes: Int64, lastWorkedOn: Date) {
        self.path = path
        self.bytes = bytes
        self.lastWorkedOn = lastWorkedOn
    }

    public var project: String { (path as NSString).deletingLastPathComponent }

    public static func find(in tree: FileNode, home: String) -> [ProjectDependencies] {
        var found: [ProjectDependencies] = []
        func visit(_ node: FileNode) {
            for child in node.children where child.isDirectory {
                // Hidden folders and Library hold tools, not projects.
                if child.name.hasPrefix(".") || child.path == home + "/Library" || child.name.hasSuffix(".app") { continue }
                guard child.name == "node_modules" else { visit(child); continue }
                guard FileManager.default.fileExists(atPath: node.path + "/package.json") else { continue }
                found.append(ProjectDependencies(path: child.path, bytes: child.bytes, lastWorkedOn: lastChange(in: node.path)))
            }
        }
        if let start = tree.node(at: home) { visit(start) }
        return found.sorted { $0.bytes > $1.bytes }
    }

    static func lastChange(in project: String) -> Date {
        let ignored: Set<String> = ["node_modules", ".DS_Store", ".next", "dist", "build"]
        var latest = Date.distantPast
        func look(_ folder: String, depth: Int) {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where !ignored.contains(name) {
                var info = stat()
                guard lstat(folder + "/" + name, &info) == 0 else { continue }
                latest = max(latest, Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)))
                if info.st_mode & S_IFMT == S_IFDIR, depth < 3, name != ".git" { look(folder + "/" + name, depth: depth + 1) }
            }
        }
        look(project, depth: 0)
        return latest
    }
}

// MARK: Snapshots

/// Local Time Machine snapshots: they keep deleted files around, and show up in no folder.
public enum LocalSnapshots {
    public static func dates() -> [String] {
        guard let text = try? Tool.run("/usr/bin/tmutil", ["listlocalsnapshotdates", DiskScanner.dataVolume]) else { return [] }
        return parse(text)
    }

    static func parse(_ text: String) -> [String] {
        text.split(separator: "\n").map(String.init).filter { $0.wholeMatch(of: /\d{4}-\d{2}-\d{2}-\d{6}/) != nil }
    }

    public static func delete(_ date: String) throws {
        guard parse(date) == [date] else { throw Tool.Failure(message: "Not a snapshot.") }
        _ = try Tool.run("/usr/bin/tmutil", ["deletelocalsnapshots", date])
    }
}
