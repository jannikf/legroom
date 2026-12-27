/// The least painful way to free a given amount.
public struct FreeingPlan: Sendable {
    /// Things Legroom can clear, in the order to do them.
    public let steps: [Finding]
    /// Worth a look when the steps aren't enough. Sizes are totals, not what you'd get back.
    public let alsoConsider: [Finding]
    public var bytes: Int64 { steps.reduce(0) { $0 + $1.bytes } }

    public init(target: Int64, findings: [Finding]) {
        var steps: [Finding] = [], left = target
        // What comes back by itself goes first; what you might miss only if that isn't enough.
        for action in [Rule.Action.delete, .bin] where left > 0 {
            var candidates = findings.filter { $0.rule.action == action }.sorted { $0.bytes > $1.bytes }
            while left > 0, !candidates.isEmpty {
                // One item that covers the rest beats several, and the smallest such item costs least.
                let index = candidates.lastIndex { $0.bytes >= left } ?? 0
                let pick = candidates.remove(at: index)
                steps.append(pick)
                left -= pick.bytes
            }
        }
        self.steps = steps
        alsoConsider = left > 0 ? Array(findings.filter { $0.rule.action == .manual }.prefix(4)) : []
    }
}
