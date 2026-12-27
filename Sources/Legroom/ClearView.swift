import LegroomCore
import SwiftUI

struct ClearView: View {
    let model: AppModel
    @State private var asking: Finding?
    @State private var topic: Rule.Topic?

    private struct Group: Identifiable {
        let action: Rule.Action
        let title: LocalizedStringKey
        let text: LocalizedStringKey
        var id: Rule.Action { action }
    }

    private static let groups = [
        Group(action: .delete, title: "Comes back by itself",
              text: "Caches and build files. Deleted at once, and rebuilt or downloaded again when needed."),
        Group(action: .bin, title: "Your call",
              text: "Things you might miss. They go to the Bin, so you can change your mind."),
        Group(action: .manual, title: "Better done elsewhere",
              text: "Clearing these from outside could lose something. Here’s how to do it properly."),
    ]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                PlannerCard(findings: model.findings, busy: model.clearing != nil || model.isMoving) { asking = $0 }
                Picker("Show", selection: $topic) {
                    Text("Everything").tag(Rule.Topic?.none)
                    Text("Everyday").tag(Rule.Topic?.some(.everyday))
                    Text("AI tools").tag(Rule.Topic?.some(.ai))
                    Text("Developer").tag(Rule.Topic?.some(.developer))
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                ForEach(Self.groups) { group in
                    let findings = model.findings.filter { $0.rule.action == group.action && (topic == nil || $0.rule.topic == topic) }
                    if !findings.isEmpty {
                        ClearGroup(title: group.title, text: group.text, findings: findings, clearing: model.clearing,
                                   reveal: model.reveal) { asking = $0 }
                    }
                }
                if model.findings.isEmpty {
                    ContentUnavailableView("Nothing to clear", systemImage: "checkmark.circle",
                                           description: Text("Legroom didn’t find anything it recognises."))
                }
            }
            .padding(24)
        }
        .confirmationDialog(asking.map { $0.rule.action == .bin ? "Move \($0.rule.title) to the Bin?" : "Clear \($0.rule.title)?" } ?? "",
                            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { finding in
            Button(finding.rule.action == .bin ? "Move to Bin" : "Clear \(finding.bytes.sizeText)", role: .destructive) {
                model.clear(finding)
            }
            Button("Cancel", role: .cancel) {}
        } message: { finding in
            Text(finding.rule.action == .bin
                 ? "\(finding.rule.consequence)"
                 : "\(finding.rule.consequence) This can’t be undone.")
        }
    }
}

private struct ClearGroup: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    let findings: [Finding]
    let clearing: Rule.ID?
    let reveal: (String) -> Void
    let ask: (Finding) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.title2.bold())
                Spacer()
                Text(findings.reduce(0) { $0 + $1.bytes }.sizeText).font(.title3).monospacedDigit().foregroundStyle(.secondary)
            }
            Text(text).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(findings) { finding in
                    FindingRow(finding: finding, isClearing: clearing == finding.id, isBusy: clearing != nil,
                               reveal: reveal, ask: { ask(finding) })
                    if finding.id != findings.last?.id { Divider().padding(.vertical, 12) }
                }
            }
            .card()
        }
    }
}

private struct FindingRow: View {
    let finding: Finding
    let isClearing: Bool
    let isBusy: Bool
    let reveal: (String) -> Void
    let ask: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: finding.rule.symbol).font(.title3).foregroundStyle(Theme.accent).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(finding.rule.title).font(.headline)
                Text(finding.rule.what)
                Text(LocalizedStringKey(finding.rule.consequence)).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 8) {
                Text(finding.bytes.sizeText).font(.headline).monospacedDigit()
                HStack(spacing: 6) {
                    if isClearing { ProgressView().controlSize(.small) }
                    Button("Show in Finder", systemImage: "magnifyingglass") { reveal(finding.nodes[0].path) }
                        .labelStyle(.iconOnly)
                        .help("Show in Finder")
                    if finding.rule.action != .manual {
                        Button(finding.rule.action == .bin ? "Move to Bin…" : "Clear…", action: ask).disabled(isBusy)
                    }
                }
            }
        }
    }
}
