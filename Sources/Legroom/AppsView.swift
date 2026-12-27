import LegroomCore
import SwiftUI

struct AppsView: View {
    let model: AppModel
    @State private var removing: InstalledApp?

    var body: some View {
        LoadingPage(state: model.apps, message: "Looking at your apps…", load: model.loadApps) { data in
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    PageHeading(title: "Apps", text: "Removing an app here takes its settings, caches and other leftovers along.",
                                bytes: data.apps.reduce(0) { $0 + $1.bytes })
                    RowsCard(items: data.apps) { app in AppRow(app: app, showsIcon: !model.isDemo) { removing = app } }
                }
                if !data.orphans.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        PageHeading(title: "Left behind",
                                    text: "These look like they belong to apps that aren’t on this Mac any more. Check the name before you collect one.",
                                    bytes: data.orphans.reduce(0) { $0 + $1.bytes })
                        RowsCard(items: data.orphans) { ItemRow(model: model, path: $0.path, bytes: $0.bytes) }
                    }
                }
            }
        }
        .sheet(item: $removing) { UninstallSheet(model: model, app: $0) }
    }
}

private struct AppRow: View {
    let app: InstalledApp
    let showsIcon: Bool
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if showsIcon {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 32, height: 32)
            } else {
                Image(systemName: "app.fill").font(.title).foregroundStyle(Theme.accent).frame(width: 32, height: 32)
            }
            Text(app.name).frame(maxWidth: .infinity, alignment: .leading)
            Text(app.lastUsed.map { String(localized: "Opened \($0.agoText)") } ?? String(localized: "No record of use"))
                .font(.callout).foregroundStyle(.secondary)
            Text(app.bytes.sizeText).monospacedDigit().frame(minWidth: 70, alignment: .trailing)
            Button("Remove…", action: remove)
        }
    }
}

private struct UninstallSheet: View {
    let model: AppModel
    let app: InstalledApp
    @State private var parts: [CollectedItem]?
    @State private var skipped: Set<String> = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let chosen = (parts ?? []).filter { !skipped.contains($0.path) }
        VStack(alignment: .leading, spacing: 14) {
            Text("Remove \(app.name)?").font(.title3.bold())
            Text("Everything ticked goes to the Bin. Leftovers can include your settings and data in this app, so untick what you want to keep.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let parts {
                List(parts) { part in
                    Toggle(isOn: Binding(get: { !skipped.contains(part.path) },
                                         set: { if $0 { skipped.remove(part.path) } else { skipped.insert(part.path) } })) {
                        HStack {
                            Text(model.shorten(part.path)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(part.bytes.sizeText).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(height: 240)
            } else {
                ProgressView().frame(maxWidth: .infinity).frame(height: 240)
            }
            HStack {
                Text(chosen.reduce(0) { $0 + $1.bytes }.sizeText).font(.headline).monospacedDigit()
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Move to Bin") { dismiss(); model.uninstall(app, parts: chosen) }
                    .buttonStyle(.borderedProminent)
                    .disabled(chosen.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 580)
        .task { parts = await model.partsToRemove(of: app) }
    }
}
