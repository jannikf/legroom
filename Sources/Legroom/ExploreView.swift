import LegroomCore
import SwiftUI

struct ExploreView: View {
    let model: AppModel
    let folder: FileNode
    let open: (String) -> Void
    @AppStorage("exploreAsMap") private var asMap = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Breadcrumbs(path: folder.path, open: open)
                Picker("View", selection: $asMap) {
                    Text("List").tag(false)
                    Text("Map").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            .padding(.horizontal, ResultsLayout.inset)
            if let guide = FolderGuide.explanation(for: folder.path, home: model.home) {
                FolderExplanation(title: guide.title, text: guide.text)
            }
            if asMap {
                DiskMap(folder: folder, open: open)
                    .padding(.horizontal, ResultsLayout.inset).padding(.bottom, ResultsLayout.inset)
            } else {
                FolderList(folder: folder, model: model, open: open)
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
        .padding(.horizontal, ResultsLayout.inset)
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
        .defaultScrollAnchor(.trailing, for: .initialOffset)
        .id(path)
        .scrollIndicators(.never)
    }
}

private struct FolderList: View {
    let folder: FileNode
    let model: AppModel
    let open: (String) -> Void

    var body: some View {
        ResultsScrollView {
            LazyVStack(spacing: 0) {
                ForEach(folder.children) { node in
                    HStack(spacing: 10) {
                        FolderRow(name: node.name, bytes: node.bytes, largest: folder.children[0].bytes,
                                  isFolder: node.isDirectory, canOpen: !node.children.isEmpty) { open(node.path) }
                        CollectButton(model: model, path: node.path, bytes: node.bytes)
                    }
                    .contextMenu { Button("Show in Finder") { model.reveal(node.path) } }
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
