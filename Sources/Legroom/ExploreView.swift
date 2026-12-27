import LegroomCore
import SwiftUI

struct ExploreView: View {
    let model: AppModel
    /// Starts in the home folder.
    @State private var chosen: String?

    var body: some View {
        if let root = model.root {
            let folder = root.node(at: chosen ?? model.home) ?? root
            VStack(alignment: .leading, spacing: 0) {
                Breadcrumbs(path: folder.path) { chosen = $0 }
                    .padding(.horizontal, 24).padding(.vertical, 14)
                Divider()
                FolderList(folder: folder, open: { chosen = $0 }, reveal: model.reveal)
            }
        }
    }
}

private struct Breadcrumbs: View {
    let path: String
    let open: (String) -> Void

    private struct Step: Identifiable { let id: String, name: String }

    private var steps: [Step] {
        var steps = [Step(id: "/", name: "Macintosh HD")], built = ""
        for part in path.split(separator: "/") {
            built += "/" + part
            steps.append(Step(id: built, name: String(part)))
        }
        return steps
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(steps) { step in
                    if step.id != "/" { Image(systemName: "chevron.forward").font(.caption2).foregroundStyle(.secondary) }
                    Button(step.name) { open(step.id) }
                        .buttonStyle(.plain)
                        .foregroundStyle(step.id == path ? .primary : .secondary)
                }
            }
        }
        .scrollIndicators(.never)
    }
}

private struct FolderList: View {
    let folder: FileNode
    let open: (String) -> Void
    let reveal: (String) -> Void

    var body: some View {
        List {
            ForEach(folder.children) { node in
                FolderRow(name: node.name, bytes: node.bytes, largest: folder.children[0].bytes,
                          isFolder: node.isDirectory, canOpen: !node.children.isEmpty) { open(node.path) }
                    .contextMenu { Button("Show in Finder") { reveal(node.path) } }
            }
            if folder.smallItemsBytes > 0 {
                HStack {
                    Text("Smaller items")
                    Spacer()
                    Text(folder.smallItemsBytes.sizeText).monospacedDigit()
                }
                .foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .id(folder.path)
    }
}

private struct FolderRow: View {
    let name: String
    let bytes: Int64
    let largest: Int64
    let isFolder: Bool
    let canOpen: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: isFolder ? "folder.fill" : "doc").foregroundStyle(Theme.accent).frame(width: 20)
                Text(name).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                GeometryReader { geometry in
                    RoundedRectangle(cornerRadius: 4).fill(Theme.accent)
                        .frame(width: max(2, geometry.size.width * CGFloat(bytes) / CGFloat(max(1, largest))))
                }
                .frame(width: 180, height: 10)
                Text(bytes.sizeText).monospacedDigit().frame(width: 80, alignment: .trailing)
                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.secondary).opacity(canOpen ? 1 : 0)
            }
            .contentShape(.rect)
            .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
        .disabled(!canOpen)
        .accessibilityElement(children: .combine)
    }
}
