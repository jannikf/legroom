import LegroomCore
import SwiftUI

struct ExploreView: View {
    let folder: FileNode
    let open: (String) -> Void
    let reveal: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Breadcrumbs(path: folder.path, open: open)
                .padding(.horizontal, ResultsLayout.inset)
            FolderList(folder: folder, open: open, reveal: reveal)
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
        .defaultScrollAnchor(.trailing, for: .initialOffset)
        .id(path)
        .scrollIndicators(.never)
    }
}

private struct FolderList: View {
    let folder: FileNode
    let open: (String) -> Void
    let reveal: (String) -> Void

    var body: some View {
        ResultsScrollView {
            LazyVStack(spacing: 0) {
                ForEach(folder.children) { node in
                    FolderRow(name: node.name, bytes: node.bytes, largest: folder.children[0].bytes,
                              isFolder: node.isDirectory, canOpen: !node.children.isEmpty) { open(node.path) }
                        .contextMenu { Button("Show in Finder") { reveal(node.path) } }
                    Divider()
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
        }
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

    private var icon: CabinIcon {
        guard isFolder else { return CabinIcon(symbol: "doc.fill", color: Theme.sky) }
        switch name {
        case "Pictures": return CabinIcon(symbol: "photo.fill", color: Theme.sky)
        case "Library": return CabinIcon(symbol: "books.vertical.fill", color: Theme.lavender)
        case "Movies": return CabinIcon(symbol: "film.fill", color: Theme.peach)
        case "Documents": return CabinIcon(symbol: "doc.on.doc.fill", color: Theme.mint)
        case "Downloads": return CabinIcon(symbol: "arrow.down.circle.fill", color: Theme.sky)
        default: return CabinIcon(symbol: "folder.fill", color: Theme.marigold)
        }
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                icon
                Text(name).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                GeometryReader { geometry in
                    Capsule().fill(Theme.accent)
                        .frame(width: max(2, geometry.size.width * CGFloat(bytes) / CGFloat(max(1, largest))))
                }
                .frame(width: 200, height: 10).background(Theme.track, in: .capsule)
                Text(bytes.sizeText).monospacedDigit().frame(width: 80, alignment: .trailing)
                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.secondary).opacity(canOpen ? 1 : 0)
            }
            .contentShape(.rect)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .disabled(!canOpen)
        .accessibilityElement(children: .combine)
    }
}
