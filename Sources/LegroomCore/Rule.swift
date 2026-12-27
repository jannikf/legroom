import Foundation

/// Something Legroom recognises: what it is, whether it can go, and what you'd lose.
public struct Rule: Sendable, Identifiable, Hashable {
    public enum Action: Sendable, Hashable {
        /// Rebuilds or downloads itself again, so it's deleted outright and the space is free at once.
        case delete
        /// Might matter to someone, so it goes to the Bin and can be put back.
        case bin
        /// Clearing it from outside would do harm. Legroom explains how to do it properly.
        case manual
    }

    public enum Topic: String, CaseIterable, Sendable { case everyday, ai, developer }
    public var topic: Topic { Catalogue.topic(of: id) }

    public let id: String
    public let title: String
    public let symbol: String
    public let action: Action
    /// `~` is the home folder; a component may contain `*`.
    public let paths: [String]
    public let what: String
    /// What happens when it's cleared, or how to clear it for `.manual`.
    public let consequence: String
    /// Apps that have to be closed first, by bundle identifier.
    public let closeFirst: [String]

    public init(id: String, title: String, symbol: String, action: Action, paths: [String],
                what: String, consequence: String, closeFirst: [String] = []) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.action = action
        self.paths = paths
        self.what = what
        self.consequence = consequence
        self.closeFirst = closeFirst
    }

    static func expand(_ path: String, home: String) -> String {
        path.hasPrefix("~/") ? home + path.dropFirst(1) : path
    }
}

/// A rule that applies to this Mac, with what it found.
public struct Finding: Sendable, Identifiable {
    public let rule: Rule
    public let nodes: [FileNode]
    public var id: String { rule.id }
    public var bytes: Int64 { nodes.reduce(0) { $0 + $1.bytes } }

    /// Largest first; rules that match nothing sizeable are left out.
    public static func all(in root: FileNode, home: String, rules: [Rule] = Catalogue.rules) -> [Finding] {
        rules.compactMap { rule in
            let nodes = rule.paths.flatMap { root.matches(for: Rule.expand($0, home: home)) }
            return nodes.isEmpty ? nil : Finding(rule: rule, nodes: nodes.sorted { $0.bytes > $1.bytes })
        }
        .sorted { $0.bytes > $1.bytes }
    }
}
