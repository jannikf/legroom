import AppKit
import PDFKit

/// A file or whole folder in the folder being tidied, and where it should go.
public struct TidyItem: Sendable, Identifiable, Hashable {
    public enum Destination: Sendable, Hashable {
        case stay
        case folder(String)
        /// A folder inside another one, for a big group.
        case subfolder(String, in: String)
        case bin(BinReason)

        /// Below the folder being tidied, like "North Air/Policy".
        public var path: String? {
            switch self {
            case .folder(let name): name
            case .subfolder(let name, in: let parent): parent + "/" + name
            case .stay, .bin: nil
            }
        }
    }
    public enum BinReason: Sendable, Hashable {
        /// The name of the identical file that stays.
        case copy(of: String)
        case oldInstaller
    }

    public let path: String
    public let bytes: Int64
    let length: Int64
    let modified: Int
    let inode: UInt64
    let isInCloudOnly: Bool
    /// A whole folder moves as it is, and never to the Bin.
    public let isFolder: Bool
    public var destination = Destination.stay

    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }
    var fileExtension: String { (path as NSString).pathExtension.lowercased() }

    init?(path: String) {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        self.path = path
        bytes = Int64(info.st_blocks) * 512
        length = info.st_size
        modified = info.st_mtimespec.tv_sec
        inode = info.st_ino
        isInCloudOnly = info.st_flags & UInt32(SF_DATALESS) != 0
        isFolder = false
    }

    init?(folder path: String) {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        self.path = path
        bytes = 0; length = 0; modified = 0; isInCloudOnly = false; isFolder = true
        inode = info.st_ino
    }

    /// For made-up data.
    public init(path: String, bytes: Int64, isFolder: Bool = false, destination: Destination) {
        self.isFolder = isFolder
        self.path = path
        self.bytes = bytes
        self.destination = destination
        length = bytes; modified = 0; inode = 0; isInCloudOnly = false
    }

    /// Still the very file that was looked at.
    var isUnchanged: Bool {
        if isFolder { return TidyItem(folder: path)?.inode == inode }
        guard let now = TidyItem(path: path) else { return false }
        return now.inode == inode && now.length == length && now.modified == modified
    }
}

/// One tidying, so it can be put back.
public struct TidyRecord: Codable, Sendable, Equatable {
    public struct Move: Codable, Sendable, Equatable {
        public let from: String
        public let to: String
    }
    public let folder: String
    public let date: Date
    public internal(set) var moves: [Move] = []
    var createdFolders: [String] = []
    /// Folders that were left empty. Missing in records from before 0.2.
    var removedFolders: [String]?
}

public struct TidyOutcome: Sendable {
    public internal(set) var done = 0
    /// Path and reason, for everything that's still where it was.
    public internal(set) var failures: [String: String] = [:]
}

/// Sorts the loose files in one folder into folders next to them. What's already in a folder is
/// left alone, nothing is overwritten, and everything can be put back.
public struct Tidier: Sendable {
    public enum Refusal: LocalizedError, Equatable {
        case notAllowed, project, unreadable

        public var errorDescription: String? {
            switch self {
            case .notAllowed: "Legroom only tidies folders inside your home folder, and never Library or hidden ones."
            case .project: "This is a project, and its files have to stay where they are."
            case .unreadable: "macOS didn’t let Legroom read this folder."
            }
        }
    }

    public let folder: String
    let home: String

    public init(folder: String, home: String = NSHomeDirectory()) throws(Refusal) {
        let parts = folder.hasPrefix(home + "/") ? folder.dropFirst(home.count + 1).split(separator: "/", omittingEmptySubsequences: false) : []
        guard let first = parts.first, first != "Library",
              !parts.contains(where: { $0.isEmpty || $0.hasPrefix(".") || Self.isPackage(String($0)) }) else { throw .notAllowed }
        var step = home
        for part in parts {
            step += "/" + part
            var info = stat()
            guard lstat(step, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { throw .notAllowed }
            if Self.isProject(step) { throw .project }
        }
        self.folder = folder
        self.home = home
    }

    static func isProject(_ path: String) -> Bool {
        [".git", "package.json", "Package.swift", "Cargo.toml", "Makefile", "pyproject.toml"]
            .contains { FileManager.default.fileExists(atPath: path + "/" + $0) }
    }

    private static func isPackage(_ name: String) -> Bool {
        ["app", "photoslibrary", "musiclibrary", "bundle", "fcpbundle", "sparsebundle", "xcodeproj"]
            .contains((name as NSString).pathExtension.lowercased())
    }

    // MARK: Looking

    /// Whether what's in this folder has to stay together: code, a program, a package like a Pages
    /// document, or a folder a download program is using. Legroom never looks for things to move in one.
    static func isClosed(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        if isPackage(name) || FolderPlanner.inUse.contains(name.lowercased()) || isProject(path) { return true }
        if (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isPackageKey]))?.isPackage == true { return true }
        return ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).contains {
            ["app", "dll", "exe", "xcodeproj", "sln", "csproj"].contains(($0 as NSString).pathExtension.lowercased())
        }
    }

    /// Somewhere in this folder, reached only through ordinary folders: no links, nothing hidden, nothing closed.
    func reaches(_ path: String) -> Bool {
        guard path.hasPrefix(folder + "/") else { return false }
        let parts = path.dropFirst(folder.count + 1).split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.contains(where: { $0.isEmpty || $0.hasPrefix(".") }) else { return false }
        var step = folder
        for part in parts.dropLast() {
            step += "/" + part
            guard Self.isRealFolder(step), !Self.isClosed(step) else { return false }
        }
        return true
    }

    /// Where something in this folder is: "" at the top, otherwise like "Work/Plans".
    public func place(of path: String) -> String {
        let parent = (path as NSString).deletingLastPathComponent
        return parent.hasPrefix(folder + "/") ? String(parent.dropFirst(folder.count + 1)) : ""
    }

    static let unfinished: Set<String> = ["crdownload", "download", "part", "partial", "tmp", "icloud"]

    /// Files right in the folder, except hidden ones and downloads that are still running.
    public func looseFiles() throws -> [TidyItem] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { throw Refusal.unreadable }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.compactMap { name in
            guard !name.hasPrefix("."), !Self.unfinished.contains((name as NSString).pathExtension.lowercased()) else { return nil }
            return TidyItem(path: folder + "/" + name)
        }
    }

    /// Folders that are already here, which files can also go into. Projects aren't for storing things in.
    public func existingFolders() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { name in
            guard Self.isUsable(name) else { return false }
            return Self.isRealFolder(folder + "/" + name) && !Self.isProject(folder + "/" + name)
        }.sorted()
    }

    static func isRealFolder(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    /// Whether this can be the name of a folder files are sorted into.
    public static func isUsable(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 100 && !name.hasPrefix(".") && !name.contains("/") && !name.contains(":")
            && name == name.trimmingCharacters(in: .whitespacesAndNewlines) && !isPackage(name)
            && !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    /// What plain rules can settle: identical copies, old installers, unpacked archives, and types that say it all.
    /// Only these rules ever suggest the Bin.
    public func sortedByRules(_ items: [TidyItem], now: Date = .now) throws -> [TidyItem] {
        var items = items
        for index in items.indices {
            let item = items[index], days = now.timeIntervalSince1970 - TimeInterval(item.modified)
            if ["dmg", "pkg", "xip", "iso"].contains(item.fileExtension) {
                items[index].destination = max(0, days) > 30 * 86_400 ? .bin(.oldInstaller) : .stay
            } else if Self.typeFolder(item.fileExtension) == "Archives",
                      Self.isRealFolder(folder + "/" + (item.name as NSString).deletingPathExtension) {
                // Already unpacked next to it, so it isn't about anything new.
                items[index].destination = .folder("Archives")
            } else if let folder = Self.certainFolder(for: item) {
                items[index].destination = .folder(folder)
            }
        }
        let candidates = items.indices.filter { items[$0].length > 0 && !items[$0].isInCloudOnly }
        for sameLength in Dictionary(grouping: candidates, by: { items[$0].length }).values where sameLength.count > 1 {
            var byContents: [String: [Int]] = [:]
            for index in sameLength {
                if let digest = try DuplicateGroup.digest(of: items[index].path, limit: nil) { byContents[digest, default: []].append(index) }
            }
            for same in byContents.values where same.count > 1 {
                // "Report.pdf" stays rather than "Report (1).pdf".
                let ordered = same.sorted { (items[$0].name.count, items[$0].name) < (items[$1].name.count, items[$1].name) }
                for index in ordered.dropFirst() { items[index].destination = .bin(.copy(of: items[ordered[0]].name)) }
            }
        }
        return items
    }

    /// For types that say what a file is, whatever it's called.
    static func certainFolder(for item: TidyItem) -> String? {
        let name = item.name.lowercased()
        let isImage = ["jpg", "jpeg", "png", "heic", "gif", "tiff", "webp", "bmp", "raw", "dng", "cr2", "nef", "svg"].contains(item.fileExtension)
        let isVideo = ["mov", "mp4", "m4v", "avi", "mkv", "webm"].contains(item.fileExtension)
        if isImage || isVideo, ["screenshot", "screen shot", "screen recording", "skærmbillede", "skærmoptagelse", "cleanshot", "scr-"].contains(where: name.hasPrefix) {
            return "Screenshots"
        }
        if isImage { return "Pictures" }
        if isVideo { return "Videos" }
        return switch item.fileExtension {
        case "mp3", "m4a", "wav", "aiff", "flac", "aac": "Audio"
        case "otf", "ttf", "ttc", "woff", "woff2": "Fonts"
        case "3mf", "stl", "obj", "step", "stp", "gcode", "f3d", "scad": "3D models"
        case "epub", "mobi", "azw3": "Books"
        default: nil
        }
    }

    /// Without Apple Intelligence: by type, which is less useful but never wrong.
    public func sortedByType(_ items: [TidyItem]) -> [TidyItem] {
        items.map { item in
            guard item.destination == .stay, let folder = Self.typeFolder(item.fileExtension) else { return item }
            var item = item
            item.destination = .folder(folder)
            return item
        }
    }

    static func typeFolder(_ fileExtension: String) -> String? {
        switch fileExtension {
        case "pdf": "PDFs"
        case "doc", "docx", "pages", "rtf", "odt", "txt", "md": "Documents"
        case "xls", "xlsx", "numbers", "csv", "ods", "tsv": "Spreadsheets"
        case "ppt", "pptx", "key", "odp": "Presentations"
        case "zip", "rar", "7z", "gz", "tar", "tgz": "Archives"
        case "json", "xml", "yaml", "yml", "html", "css", "js", "ts", "py", "sh", "sql", "swift", "log": "Code"
        default: nil
        }
    }

    /// The first words of a file, to tell what it's about. Never downloads one from iCloud.
    static func beginning(of item: TidyItem, words: Int = 80, length: Int = 350) -> String {
        guard !item.isInCloudOnly, item.length > 0, item.length < 30_000_000 else { return "" }
        let url = URL(fileURLWithPath: item.path)
        let text: String? = autoreleasepool {
            switch item.fileExtension {
            case "pdf": return PDFDocument(url: url)?.page(at: 0)?.string
            case "txt", "md", "csv", "tsv":
                guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
                defer { try? handle.close() }
                return (try? handle.read(upToCount: max(4096, length * 2))).map { String(decoding: $0, as: UTF8.self) }
            case "docx", "doc", "rtf", "odt":
                return try? NSAttributedString(url: url, options: [:], documentAttributes: nil).string
            default: return nil
            }
        }
        return String((text ?? "").split(whereSeparator: \.isWhitespace).prefix(words).joined(separator: " ").prefix(length))
    }

    // MARK: Moving

    /// Moves each item where it's set to go. Copies go to the Bin first, while the file they're
    /// a copy of is still where it was found.
    public func apply(_ items: [TidyItem], now: Date = .now) -> (record: TidyRecord, outcome: TidyOutcome) {
        apply(items, now: now) { [home] path in Cleaner(home: home).moveToBin([path]).placeInBin[path] }
    }

    /// `binFolder` gets folders with nothing left but what Finder keeps there, and says where they went.
    func apply(_ items: [TidyItem], now: Date = .now, binFolder: (String) -> String?) -> (record: TidyRecord, outcome: TidyOutcome) {
        var record = TidyRecord(folder: folder, date: now), outcome = TidyOutcome()
        let leaving = Set(items.filter { if case .bin = $0.destination { true } else { false } }.map(\.name))
        func isOurs(_ item: TidyItem) -> Bool { (item.path as NSString).deletingLastPathComponent == folder }
        for item in items {
            guard case .bin(let reason) = item.destination else { continue }
            guard isOurs(item), !item.isFolder, item.isUnchanged else { outcome.failures[item.path] = "It has changed since Legroom looked."; continue }
            if case .copy(let original) = reason {
                guard !leaving.contains(original), let kept = TidyItem(path: folder + "/" + original), kept.length == item.length,
                      let digest = try? DuplicateGroup.digest(of: kept.path, limit: nil),
                      digest == (try? DuplicateGroup.digest(of: item.path, limit: nil))
                else { outcome.failures[item.path] = "The file it’s a copy of has changed."; continue }
            }
            let result = Cleaner(home: home).moveToBin([item.path])
            outcome.failures.merge(result.failures) { $1 }
            if result.cleared.contains(item.path) {
                outcome.done += 1
                if let place = result.placeInBin[item.path] { record.moves.append(.init(from: item.path, to: place)) }
            }
        }
        // A folder that others go into stays where it is.
        let receiving = items.compactMap { $0.destination.path?.lowercased() }
        // Files leave a folder before it moves itself, and inner folders before outer ones.
        func depth(_ item: TidyItem) -> Int { item.path.count { $0 == "/" } }
        let ordered = items.filter { !$0.isFolder } + items.filter(\.isFolder).sorted { depth($0) > depth($1) }
        for item in ordered {
            let names: [String] = switch item.destination {
            case .folder(let name): [name]
            case .subfolder(let name, in: let parent): [parent, name]
            case .stay, .bin: []
            }
            guard !names.isEmpty else { continue }
            guard reaches(item.path), item.isUnchanged else { outcome.failures[item.path] = "It has changed since Legroom looked."; continue }
            if let wrong = names.first(where: { !Self.isUsable($0) }) { outcome.failures[item.path] = "“\(wrong)” can’t be the name of a folder."; continue }
            let current = String(item.path.dropFirst(folder.count + 1))
            if item.isFolder, !FolderPlanner.canMove(folder: current)
                || receiving.contains(where: { $0 == current.lowercased() || $0.hasPrefix(current.lowercased() + "/") }) {
                outcome.failures[item.path] = "This folder has to stay where it is."
                continue
            }
            var target = folder, blocked: String?
            for name in names where blocked == nil {
                target += "/" + name
                if mkdir(target, 0o755) == 0 {
                    record.createdFolders.append(target)
                } else if !Self.isRealFolder(target) || Self.isClosed(target) {
                    blocked = name
                }
            }
            if let blocked { outcome.failures[item.path] = "“\(blocked)” isn’t a folder Legroom can use."; continue }
            // Already there.
            guard (item.path as NSString).deletingLastPathComponent != target else { continue }
            switch Self.move(item.path, into: target, isFolder: item.isFolder) {
            case .success(let place):
                record.moves.append(.init(from: item.path, to: place))
                outcome.done += 1
            case .failure(let error): outcome.failures[item.path] = error.localizedDescription
            }
        }
        // The innermost first, or the outer ones aren't empty yet.
        for created in record.createdFolders.reversed() where rmdir(created) == 0 { record.createdFolders.removeAll { $0 == created } }
        // Then the folders that were left empty, from the inside out.
        var left: Set<String> = [], removed: [String] = []
        for move in record.moves {
            var step = (move.from as NSString).deletingLastPathComponent
            while step.hasPrefix(folder + "/") { left.insert(step); step = (step as NSString).deletingLastPathComponent }
        }
        for path in left.sorted(by: { ($0.count { $0 == "/" }, $1) > ($1.count { $0 == "/" }, $0) }) where Self.isRealFolder(path) {
            if rmdir(path) == 0 {
                removed.append(path)
            } else if (try? FileManager.default.contentsOfDirectory(atPath: path)) == [".DS_Store"], let place = binFolder(path) {
                record.moves.append(.init(from: path, to: place))
            }
        }
        record.removedFolders = removed
        return (record, outcome)
    }

    /// "Name 2.pdf" when there's a "Name.pdf" already. macOS itself refuses to overwrite.
    private static func move(_ path: String, into target: String, isFolder: Bool) -> Result<String, POSIXError> {
        let name = (path as NSString).lastPathComponent as NSString
        let suffix = isFolder || name.pathExtension.isEmpty ? "" : "." + name.pathExtension
        let plain = isFolder ? name as String : name.deletingPathExtension
        for number in 1...200 {
            let place = target + "/" + (number == 1 ? name as String : "\(plain) \(number)\(suffix)")
            if renamex_np(path, place, UInt32(RENAME_EXCL)) == 0 { return .success(place) }
            if errno != EEXIST { return .failure(POSIXError(.init(rawValue: errno) ?? .EIO)) }
        }
        return .failure(POSIXError(.EEXIST))
    }

    /// Puts everything back, and removes the folders that were made if they're empty again.
    /// The record that's returned holds what couldn't be put back.
    public static func undo(_ record: TidyRecord) -> (left: TidyRecord, outcome: TidyOutcome) {
        var left = record, outcome = TidyOutcome()
        left.moves = []
        let removed = (record.removedFolders ?? []).sorted()
        for move in record.moves.reversed() {
            for folder in removed where move.from.hasPrefix(folder + "/") { mkdir(folder, 0o755) }
            if renamex_np(move.to, move.from, UInt32(RENAME_EXCL)) == 0 {
                outcome.done += 1
            } else {
                outcome.failures[move.to] = errno == EEXIST ? "There’s another file with its old name."
                    : errno == ENOENT ? "It isn’t where Legroom put it any more." : String(cString: strerror(errno))
                left.moves.insert(move, at: 0)
            }
        }
        if left.moves.isEmpty { left.removedFolders = nil }
        left.createdFolders = record.createdFolders.reversed().filter { rmdir($0) != 0 && errno != ENOENT }.reversed()
        return (left, outcome)
    }
}
