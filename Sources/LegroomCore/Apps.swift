import CoreServices
import Foundation

public struct InstalledApp: Sendable, Identifiable, Hashable {
    public let path: String
    public let name: String
    public let bundleID: String
    public let bytes: Int64
    public let lastUsed: Date?
    /// What it calls itself, which can differ from its file name: Visual Studio Code is "Code".
    public let internalName: String?
    public var id: String { path }

    public init(path: String, name: String, bundleID: String, bytes: Int64, lastUsed: Date?, internalName: String? = nil) {
        self.path = path
        self.name = name
        self.bundleID = bundleID
        self.bytes = bytes
        self.lastUsed = lastUsed
        self.internalName = internalName
    }

    /// Apps in the Applications folders, one folder deep.
    public static func all(home: String, tree: FileNode?) -> [InstalledApp] {
        var paths: [String] = []
        for folder in ["/Applications", home + "/Applications"] {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where !name.hasPrefix(".") {
                let path = folder + "/" + name
                if name.hasSuffix(".app") { paths.append(path); continue }
                paths += ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [])
                    .filter { $0.hasSuffix(".app") }.map { path + "/" + $0 }
            }
        }
        return paths.compactMap { path in
            var info = stat()
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                  let bundle = Bundle(path: path), let id = bundle.bundleIdentifier else { return nil }
            let opened = MDItemCreate(nil, path as CFString).flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) } as? Date
            return InstalledApp(path: path, name: ((path as NSString).lastPathComponent as NSString).deletingPathExtension,
                                bundleID: id, bytes: tree?.node(at: path)?.bytes ?? 0, lastUsed: opened,
                                internalName: bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
        }
        .sorted { $0.bytes > $1.bytes }
    }
}

/// Finds what an app leaves in ~/Library. Only exact matches on its identifier or name: a missed
/// file costs a little space, a wrong one costs somebody their data.
public struct Leftovers: Sendable {
    let home: String
    let apps: [InstalledApp]

    public init(home: String, apps: [InstalledApp]) {
        self.home = home
        self.apps = apps
    }

    public func paths(for app: InstalledApp) -> [String] {
        let others = apps.filter { $0.path != app.path }
        // A second copy of the app still needs them.
        guard !others.contains(where: { $0.bundleID.caseInsensitiveCompare(app.bundleID) == .orderedSame }),
              app.bundleID.contains(".") else { return [] }
        let library = home + "/Library/", id = app.bundleID
        var candidates = ["Application Support/\(id)", "Caches/\(id)", "Caches/\(id).ShipIt", "Containers/\(id)",
                          "Application Scripts/\(id)", "HTTPStorages/\(id)", "HTTPStorages/\(id).binarycookies",
                          "WebKit/\(id)", "Logs/\(id)", "Preferences/\(id).plist",
                          "Saved Application State/\(id).savedState"]
        for name in Set([app.name, app.internalName ?? app.name]) {
            let isShared = others.contains { other in
                [other.name, other.internalName].contains { $0?.caseInsensitiveCompare(name) == .orderedSame }
            }
            // Names come from the app, so they mustn't be able to point somewhere else.
            guard name.count > 2, !name.contains("/"), !name.hasPrefix("."), !isShared else { continue }
            candidates += ["Application Support/\(name)", "Caches/\(name)", "Logs/\(name)"]
        }
        // Its extensions, unless the longer name is an app of its own.
        for folder in ["Containers", "Application Scripts"] {
            candidates += contents(of: library + folder)
                .filter { name in
                    name.hasPrefix(id + ".") && !others.contains { name == $0.bundleID || name.hasPrefix($0.bundleID + ".") }
                }
                .map { folder + "/" + $0 }
        }
        return Set(candidates.map { library + $0 }).filter { FileManager.default.fileExists(atPath: $0) }.sorted()
    }

    /// Sizeable folders named after an app that's no longer here. `isInstalled` gets the last say,
    /// for apps kept outside the Applications folders.
    public func orphans(in tree: FileNode, isInstalled: (String) -> Bool) -> [FileNode] {
        let vendors = Set(apps.compactMap { Self.vendor($0.bundleID) })
        return ["Application Support", "Caches", "Containers", "HTTPStorages", "WebKit"]
            .flatMap { tree.node(at: home + "/Library/" + $0)?.children ?? [] }
            .filter { node in
                guard let vendor = Self.vendor(node.name), vendor != "com.apple", !vendors.contains(vendor) else { return false }
                let id = node.name.replacingOccurrences(of: ".ShipIt", with: "")
                return !isInstalled(id)
            }
            .sorted { $0.bytes > $1.bytes }
    }

    /// "com.example" for "com.example.app"; nil for anything not named like an app.
    static func vendor(_ id: String) -> String? {
        let parts = id.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        let domains: Set<Substring> = ["com", "org", "net", "io", "app", "dev", "co", "ai", "de", "dk", "me", "eu", "uk", "us", "fr", "se", "no", "nl"]
        guard parts.count >= 3, domains.contains(parts[0]), !parts.contains("") else { return nil }
        return parts[0] + "." + parts[1]
    }

    private func contents(of folder: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
    }
}
