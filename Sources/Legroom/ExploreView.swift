import LegroomCore
import SwiftUI

struct ExploreView: View {
    let model: AppModel
    /// Starts in the home folder.
    @State private var chosen: String?
    @AppStorage("exploreAsMap") private var asMap = false

    var body: some View {
        if let root = model.root {
            let folder = root.node(at: chosen ?? model.home) ?? root
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Breadcrumbs(path: folder.path) { chosen = $0 }
                    Picker("View", selection: $asMap) {
                        Label("List", systemImage: "list.bullet").tag(false)
                        Label("Map", systemImage: "square.grid.3x1.below.line.grid.1x2").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.horizontal, 24).padding(.vertical, 12)
                Divider()
                if let guide = FolderGuide.explanation(for: folder.path, home: model.home) {
                    FolderExplanation(title: guide.title, text: guide.text)
                    Divider()
                }
                if asMap {
                    DiskMap(folder: folder) { chosen = $0 }.padding(24)
                } else {
                    FolderList(folder: folder, model: model) { chosen = $0 }
                }
            }
        }
    }
}

private struct FolderExplanation: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(LocalizedStringKey(text)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 24).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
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
    let model: AppModel
    let open: (String) -> Void

    var body: some View {
        List {
            ForEach(folder.children) { node in
                HStack(spacing: 10) {
                    FolderRow(name: node.name, bytes: node.bytes, largest: folder.children[0].bytes,
                              isFolder: node.isDirectory, canOpen: !node.children.isEmpty) { open(node.path) }
                    CollectButton(model: model, path: node.path, bytes: node.bytes)
                }
                .contextMenu { Button("Show in Finder") { model.reveal(node.path) } }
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

/// The folder as boxes, each as large as its share. Click one to look inside.
private struct DiskMap: View {
    let folder: FileNode
    let open: (String) -> Void

    private struct Box: Identifiable {
        let id: String
        let name: String
        let bytes: Int64
        let canOpen: Bool
    }

    private var boxes: [Box] {
        var items = folder.children.prefix(40).map { Box(id: $0.path, name: $0.name, bytes: $0.bytes, canOpen: !$0.children.isEmpty) }
        let rest = folder.bytes - items.reduce(0) { $0 + $1.bytes }
        if rest > 0 { items.append(Box(id: "rest", name: String(localized: "Smaller items"), bytes: rest, canOpen: false)) }
        return items.sorted { $0.bytes > $1.bytes }
    }

    var body: some View {
        let boxes = boxes
        TreemapLayout(values: boxes.map { Double($0.bytes) }) {
            ForEach(boxes) { box in
                Button { open(box.id) } label: { MapBox(name: box.name, bytes: box.bytes, isRest: box.id == "rest") }
                    .buttonStyle(.plain)
                    .disabled(!box.canOpen)
                    .help(Text(verbatim: "\(box.name): \(box.bytes.sizeText)"))
            }
        }
    }
}

private struct TreemapLayout: Layout {
    let values: [Double]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 400, height: 300))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, box) in zip(subviews, Treemap.layout(values, in: bounds)) {
            view.place(at: box.origin, proposal: ProposedViewSize(width: max(0, box.width - 2), height: max(0, box.height - 2)))
        }
    }
}

private struct MapBox: View {
    let name: String
    let bytes: Int64
    let isRest: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(isRest ? Theme.track : Theme.map)
            .overlay(alignment: .topLeading) {
                // No label at all rather than a cut-off one.
                ViewThatFits {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font(.callout.weight(.semibold))
                        Text(bytes.sizeText).font(.caption).monospacedDigit()
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .padding(8)
                    Color.clear
                }
            }
            .contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(name), \(bytes.sizeText)"))
    }
}
