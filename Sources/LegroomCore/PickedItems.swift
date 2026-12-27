import Foundation

/// Moving things people picked themselves to the Bin. Rules don't vouch for these, so nothing is
/// ever deleted outright, and places where removing files does more than free space are refused.
extension Cleaner {
    public enum PickRefusal: Error, Equatable {
        case outside, essential, cloud, insidePackage, symlink, missing

        public var explanation: String {
            switch self {
            case .outside: "Legroom only moves things from your home folder and Applications."
            case .essential: "Your Mac or an app depends on this folder."
            case .cloud: "This is synced, so removing it here would remove it from your other devices too."
            case .insidePackage: "This belongs to an app or library that keeps track of its own files."
            case .symlink: "This is a link to somewhere else."
            case .missing: "This is already gone."
            }
        }
    }

    /// Folders that hold other things. What's inside them can go, but not the folders themselves.
    private static let essential: Set<String> = [
        "Applications", "Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public",
        ".Trash", ".ssh", ".gnupg", ".claude", ".config", ".zshrc", ".zprofile", ".gitconfig",
    ]
    /// Under ~/Library: neither these folders nor anything in them.
    private static let untouchable: Set<String> = [
        "Keychains", "Mail", "Messages", "Calendars", "Accounts", "Photos", "Safari", "IdentityServices", "HomeKit",
        "Passes", "Biome", "PersonalizationPortrait", "Daemon Containers",
    ]
    private static let packages = [".app", ".photoslibrary", ".musiclibrary", ".tvlibrary", ".imovielibrary",
                                   ".fcpbundle", ".logicx", ".sparsebundle"]

    public func checkPicked(_ path: String) throws(PickRefusal) {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst().map(String.init)
        guard path.hasPrefix("/"), !parts.isEmpty, !parts.contains(where: { $0 == ".." || $0 == "." || $0.isEmpty })
        else { throw .outside }

        let base: String
        if path.hasPrefix(home + "/") {
            base = home
            let inside = path.dropFirst(home.count + 1).split(separator: "/").map(String.init)
            if inside.count == 1, Self.essential.contains(inside[0]) { throw .essential }
            if inside[0] == ".Trash" || inside[0] == ".ssh" || inside[0] == ".gnupg" { throw .essential }
            if inside[0] == "Library" {
                if ["Mobile Documents", "CloudStorage"].contains(inside[1]) { throw .cloud }
                // Library/Caches and its neighbours are shared by every app; what's in them isn't.
                if inside.count == 2 || Self.untouchable.contains(inside[1]) { throw .essential }
            }
        } else if path.hasPrefix("/Applications/") {
            base = "/Applications"
            guard path.hasSuffix(".app") else { throw .outside }
        } else {
            throw .outside
        }

        let ancestors = path.dropFirst(base.count + 1).split(separator: "/").dropLast()
        if ancestors.contains(where: { part in Self.packages.contains { part.lowercased().hasSuffix($0) } }) {
            throw .insidePackage
        }
        if path.lowercased().hasSuffix(".photoslibrary") { throw .essential }

        var step = base
        for part in path.dropFirst(base.count + 1).split(separator: "/") {
            step += "/" + part
            var info = stat()
            guard lstat(step, &info) == 0 else { throw .missing }
            if info.st_mode & S_IFMT == S_IFLNK { throw .symlink }
        }
    }

    /// With `first`, nothing else moves unless that did: an app that can't be removed keeps its settings.
    public func moveToBin(_ paths: [String], first: String? = nil) -> Outcome {
        var outcome = Outcome()
        if let first {
            outcome = moveToBin([first])
            guard outcome.failures.isEmpty else { return outcome }
        }
        for path in Self.withoutNested(paths) where path != first {
            do {
                try checkPicked(path)
                var place: NSURL?
                try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &place)
                outcome.placeInBin[path] = place?.path
                outcome.cleared.append(path)
            } catch let refusal as PickRefusal {
                outcome.failures[path] = refusal.explanation
            } catch {
                outcome.failures[path] = error.localizedDescription
            }
        }
        return outcome
    }

    /// A folder already covers what's in it.
    public static func withoutNested(_ paths: [String]) -> [String] {
        let all = Set(paths)
        return all.filter { path in
            var parent = (path as NSString).deletingLastPathComponent
            while parent.count > 1 {
                if all.contains(parent) { return false }
                parent = (parent as NSString).deletingLastPathComponent
            }
            return true
        }.sorted()
    }
}
