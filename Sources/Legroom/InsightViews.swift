import LegroomCore
import SwiftUI

struct GrowthCard: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("What grew?").font(.headline)
                Spacer()
                Picker("Since", selection: $model.comparedWith) {
                    ForEach(model.records) { record in
                        Text(record.date, format: .dateTime.day().month().hour().minute()).tag(Date?.some(record.date))
                    }
                }
                .frame(width: 210)
            }
            if model.growth.isEmpty {
                Text("Nothing changed by more than 100 MB.").foregroundStyle(.secondary)
            }
            ForEach(model.growth.filter { $0.change > 0 }.prefix(5)) { GrowthRow(growth: $0, path: model.shorten($0.path)) }
            ForEach(model.growth.filter { $0.change < 0 }.suffix(3)) { GrowthRow(growth: $0, path: model.shorten($0.path)) }
        }
        .card()
    }
}

private struct GrowthRow: View {
    let growth: Growth
    let path: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: growth.change > 0 ? "arrow.up.right" : "arrow.down.right")
                .foregroundStyle(.secondary).frame(width: 22)
            Text(path).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: (growth.change > 0 ? "+" : "−") + abs(growth.change).sizeText).monospacedDigit()
            Text("now \(growth.now.sizeText)").font(.callout).foregroundStyle(.secondary).monospacedDigit()
                .frame(minWidth: 90, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

struct HiddenSpaceCard: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Space macOS manages").font(.headline)
            if model.purgeable > 0 {
                HStack {
                    Text("macOS clears this by itself when something needs the room.").foregroundStyle(.secondary)
                    Spacer()
                    Text(model.purgeable.sizeText).monospacedDigit()
                }
            }
            if !model.snapshots.isEmpty {
                Text("Time Machine snapshots on this Mac keep files you’ve already deleted. macOS doesn’t say how large each one is. Deleting one doesn’t touch your backup disk.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(model.snapshots, id: \.self) { SnapshotRow(date: $0) { model.deleteSnapshot($0) } }
            }
        }
        .card()
    }
}

private struct SnapshotRow: View {
    let date: String
    let delete: (String) -> Void
    @State private var asking = false

    var body: some View {
        HStack {
            Text(date).monospacedDigit()
            Spacer()
            Button("Delete…") { asking = true }
        }
        .confirmationDialog("Delete this snapshot?", isPresented: $asking) {
            Button("Delete", role: .destructive) { delete(date) }
        } message: { Text("You can no longer go back to that moment without your backup disk.") }
    }
}

/// "I need 20 GB."
struct PlannerCard: View {
    let findings: [Finding]
    let busy: Bool
    let ask: (Finding) -> Void
    @State private var wanted = 20

    var body: some View {
        let plan = FreeingPlan(target: Int64(wanted) * 1_000_000_000, findings: findings)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("I need").font(.headline)
                TextField("Gigabytes", value: $wanted, format: .number).labelsHidden().frame(width: 60).multilineTextAlignment(.trailing)
                Text("GB").font(.headline)
                Stepper("Gigabytes", value: $wanted, in: 1...1000, step: 5).labelsHidden()
            }
            Text(plan.bytes >= Int64(wanted) * 1_000_000_000
                 ? "This is the least painful way to get there:"
                 : "Legroom can clear \(plan.bytes.sizeText) of that. The rest has to come from things only you can judge.")
                .foregroundStyle(.secondary)
            ForEach(plan.steps) { step in
                HStack(spacing: 10) {
                    Image(systemName: step.rule.symbol).foregroundStyle(Theme.accent).frame(width: 22)
                    Text(step.rule.title)
                    if step.rule.action == .bin { Text("You might miss this").font(.callout).foregroundStyle(.secondary) }
                    Spacer()
                    Text(step.bytes.sizeText).monospacedDigit()
                    Button(step.rule.action == .bin ? "Move to Bin…" : "Clear…") { ask(step) }.disabled(busy)
                }
            }
            if !plan.alsoConsider.isEmpty {
                Text("Worth a look: \(plan.alsoConsider.map { "\($0.rule.title) (\($0.bytes.sizeText))" }.formatted())")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }
}

struct HistoryView: View {
    let items: [ClearedItem]

    var body: some View {
        if items.isEmpty {
            ContentUnavailableView("Nothing cleared yet", systemImage: "clock.arrow.circlepath",
                                   description: Text("What you clear with Legroom shows up here."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    PageHeading(title: "Cleared so far", text: "Things moved to the Bin count too. Their space came back when you emptied it.",
                                bytes: items.reduce(0) { $0 + $1.bytes })
                    RowsCard(items: items) { item in
                        HStack(spacing: 12) {
                            Image(systemName: item.toBin ? "trash" : "sparkles").foregroundStyle(Theme.accent).frame(width: 22)
                            Text(item.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Text(item.toBin ? "Moved to Bin" : "Cleared").font(.callout).foregroundStyle(.secondary)
                            Text(item.date, format: .dateTime.day().month().year()).font(.callout).foregroundStyle(.secondary)
                            Text(item.bytes.sizeText).monospacedDigit().frame(minWidth: 70, alignment: .trailing)
                        }
                    }
                }
                .padding(24)
            }
        }
    }
}

struct MenuBarContent: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let usage = model.usage { Text("\(usage.free.sizeText) free of \(usage.total.sizeText)") }
        if let cause = model.likelyCause {
            Text("\((cause.path as NSString).lastPathComponent) grew by \(cause.change.sizeText)")
        }
        Divider()
        Button("Open Legroom") { open() }
        Button("Scan Again") { open(); model.startScan() }.disabled(model.phase == .scanning)
        Divider()
        Button("Check for Updates…") { Updater.shared.check(userInitiated: true) }
        SettingsLink { Text("Settings…") }
        Button("Quit Legroom") { NSApp.terminate(nil) }
    }

    private func open() {
        openWindow(id: "main")
        NSApp.activate()
    }
}
