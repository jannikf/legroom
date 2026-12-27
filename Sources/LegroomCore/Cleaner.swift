import Foundation

/// Clears what a rule describes, and nothing else.
///
/// Every path is checked again right before it's touched: it has to be inside the home folder,
/// match the rule, and be reached without passing a symlink.
public struct Cleaner: Sendable {
    public enum Refusal: Error, Equatable {
        case notClearable, outsideHome, notInRule, symlink, missing
    }

    public struct Outcome: Sendable {
        public var cleared: [String] = []
        /// Path and reason, for everything that's still there.
        public var failures: [String: String] = [:]
        /// Where things went, for those moved to the Bin.
        public var placeInBin: [String: String] = [:]
        public init() {}
    }

    let home: String

    public init(home: String = NSHomeDirectory()) { self.home = home }

    public func check(_ path: String, for rule: Rule) throws(Refusal) {
        guard rule.action != .manual else { throw .notClearable }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard path.hasPrefix(home + "/"), !parts.contains(".."), !parts.contains("."),
              !parts.dropFirst().contains("") else { throw .outsideHome }
        guard rule.paths.contains(where: { PathPattern.matches(path: path, pattern: Rule.expand($0, home: home)) })
        else { throw .notInRule }
        // From the home folder down, no step may be a symlink to somewhere else.
        var step = home
        for part in path.dropFirst(home.count + 1).split(separator: "/") {
            step += "/" + part
            var info = stat()
            guard lstat(step, &info) == 0 else { throw .missing }
            if info.st_mode & S_IFMT == S_IFLNK { throw .symlink }
        }
    }

    public func clear(_ paths: [String], for rule: Rule) -> Outcome {
        var outcome = Outcome()
        for path in paths {
            do {
                try check(path, for: rule)
                try clear(URL(fileURLWithPath: path), action: rule.action)
                outcome.cleared.append(path)
            } catch let refusal as Refusal {
                outcome.failures[path] = "Left alone: \(refusal.explanation)"
            } catch {
                outcome.failures[path] = error.localizedDescription
            }
        }
        return outcome
    }

    private func clear(_ url: URL, action: Rule.Action) throws {
        let files = FileManager.default
        switch action {
        case .manual:
            throw Refusal.notClearable
        case .bin:
            try files.trashItem(at: url, resultingItemURL: nil)
        case .delete:
            // The folder itself stays, as some tools expect it to be there.
            var firstError: Error?
            for item in try files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
                do { try files.removeItem(at: item) } catch { firstError = firstError ?? error }
            }
            if let firstError { throw firstError }
        }
    }
}

extension Cleaner.Refusal {
    var explanation: String {
        switch self {
        case .notClearable: "Legroom doesn't clear this itself."
        case .outsideHome: "it isn't inside your home folder."
        case .notInRule: "it isn't what this item describes."
        case .symlink: "it's a link to somewhere else."
        case .missing: "it's already gone."
        }
    }
}
