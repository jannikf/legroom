import LegroomCore
import SwiftUI

/// Shows a page's contents once they're worked out, and starts working them out.
struct LoadingPage<Value: Sendable, Content: View>: View {
    let state: Loadable<Value>
    let message: LocalizedStringKey
    let load: () async -> Void
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        Group {
            switch state {
            case .loaded(let value):
                ScrollView { content(value).padding(24) }
            case .failed(let reason):
                ContentUnavailableView("That didn’t work", systemImage: "exclamationmark.triangle", description: Text(reason))
            case .idle, .loading:
                VStack(spacing: 12) {
                    ProgressView()
                    Text(message).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: state.isIdle) { if state.isIdle { await load() } }
    }
}

struct CollectButton: View {
    let model: AppModel
    let path: String
    let bytes: Int64

    var body: some View {
        let collected = model.isCollected(path)
        Button(collected ? "Remove from the collector" : "Add to the collector",
               systemImage: collected ? "checkmark.circle.fill" : "plus.circle") {
            model.toggleCollected(path, bytes: bytes)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(.title3)
        .foregroundStyle(collected ? Theme.accent : .secondary)
        .help(collected ? "Remove from the collector" : "Add to the collector")
    }
}

struct RevealButton: View {
    let model: AppModel
    let path: String

    var body: some View {
        Button("Show in Finder", systemImage: "magnifyingglass") { model.reveal(path) }
            .labelStyle(.iconOnly)
            .help("Show in Finder")
    }
}

/// One file or folder: its name, where it is, a remark and its size.
struct ItemRow: View {
    let model: AppModel
    let path: String
    let bytes: Int64
    var title: String?
    var remark: String?
    var canCollect = true

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title ?? (path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text(model.shorten((path as NSString).deletingLastPathComponent))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let remark { Text(remark).font(.callout).foregroundStyle(.secondary) }
            Text(bytes.sizeText).monospacedDigit().frame(minWidth: 70, alignment: .trailing)
            RevealButton(model: model, path: path)
            CollectButton(model: model, path: path, bytes: bytes).disabled(!canCollect).opacity(canCollect ? 1 : 0.25)
        }
    }
}

/// Rows with a line between them, on a card.
struct RowsCard<Data: RandomAccessCollection, Row: View>: View where Data.Element: Identifiable {
    let items: Data
    @ViewBuilder let row: (Data.Element) -> Row

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { item in
                row(item)
                if item.id != items.last?.id { Divider().padding(.vertical, 9) }
            }
        }
        .card()
    }
}

struct PageHeading: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    var bytes: Int64?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.title2.bold())
                Spacer()
                if let bytes { Text(bytes.sizeText).font(.title3).monospacedDigit().foregroundStyle(.secondary) }
            }
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CollectorBar: View {
    let model: AppModel
    @State private var reviewing = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "tray.full").foregroundStyle(Theme.accent)
            Text(model.collected.count == 1 ? "1 item" : "\(model.collected.count) items")
            Text(model.collectedBytes.sizeText).font(.headline).monospacedDigit()
            Spacer()
            Button("Empty the collector") { model.collected = [] }
            Button("Review…") { reviewing = true }.buttonStyle(.borderedProminent)
        }
        .disabled(model.isMoving)
        .padding(.horizontal, 24).padding(.vertical, 12)
        .background(Theme.surface)
        .overlay(alignment: .top) { Divider() }
        .sheet(isPresented: $reviewing) { CollectorSheet(model: model) }
    }
}

private struct CollectorSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Move \(model.collectedBytes.sizeText) to the Bin?").font(.title3.bold())
            Text("You can put things back until you empty the Bin. That’s also when the space is freed.").foregroundStyle(.secondary)
            List(model.collected) { item in
                HStack {
                    Text(model.shorten(item.path)).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(item.bytes.sizeText).monospacedDigit().foregroundStyle(.secondary)
                    CollectButton(model: model, path: item.path, bytes: item.bytes)
                }
            }
            .frame(height: 260)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Move to Bin") { dismiss(); model.moveCollected() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.collected.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 560)
    }
}

extension AppModel {
    func shorten(_ path: String) -> String {
        path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}

extension Date {
    /// "3 months ago"
    var agoText: String { formatted(.relative(presentation: .named)) }
}
