import ImageIO
import LegroomCore
import SwiftUI

struct LargeFilesView: View {
    let model: AppModel
    @State private var months = 6

    var body: some View {
        LoadingPage(state: model.largeFiles, message: "Looking for large and old files…", load: model.loadLargeFiles) { files in
            let limit = Calendar.current.date(byAdding: .month, value: -months, to: .now) ?? .now
            let downloads = files.filter(\.isForgottenDownload)
            let large = files.filter { !$0.isForgottenDownload && $0.file.bytes >= 100_000_000 && (months == 0 || $0.lastUsed < limit) }
            VStack(alignment: .leading, spacing: 28) {
                if !downloads.isEmpty {
                    LargeFileSection(model: model, title: "Forgotten downloads",
                                     text: "Installers and archives that have been in Downloads for over a month.", files: downloads)
                }
                Picker("Not opened for", selection: $months) {
                    Text("Any time").tag(0)
                    Text("6 months").tag(6)
                    Text("1 year").tag(12)
                    Text("2 years").tag(24)
                }
                .frame(width: 220)
                if large.isEmpty {
                    ContentUnavailableView("No large files like that", systemImage: "checkmark.circle")
                } else {
                    LargeFileSection(model: model, title: "Large files",
                                     text: "Your own files over 100 MB. When one was last opened is as far as macOS knows.", files: large)
                }
            }
        }
    }
}

private struct LargeFileSection: View {
    let model: AppModel
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    let files: [LargeFile]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PageHeading(title: title, text: text, bytes: files.reduce(0) { $0 + $1.file.bytes })
            RowsCard(items: files) { item in
                ItemRow(model: model, path: item.file.path, bytes: item.file.bytes, remark: item.file.sharesItsSpace
                        ? String(localized: "Shares its space with a copy, so removing only this frees nothing")
                        : item.lastUsed.agoText)
            }
        }
    }
}

struct DuplicatesView: View {
    let model: AppModel

    var body: some View {
        LoadingPage(state: model.duplicates, message: "Comparing files. Large ones take a while…", load: model.loadDuplicates) { groups in
            if groups.isEmpty {
                ContentUnavailableView("No duplicates", systemImage: "checkmark.circle",
                                       description: Text("None of your files over 1 MB are the same."))
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    PageHeading(title: "Duplicates",
                                text: "Files with exactly the same contents. One copy always stays. Two projects may each need their own, so check where they are. Copies that already share their space on disk aren’t listed, as removing one frees nothing.",
                                bytes: groups.reduce(0) { $0 + $1.spare })
                    ForEach(groups) { DuplicateCard(model: model, group: $0) }
                }
            }
        }
    }
}

private struct DuplicateCard: View {
    let model: AppModel
    let group: DuplicateGroup

    var body: some View {
        let staying = group.files.filter { !model.isCollected($0.path) }.count
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(group.files.count) copies").font(.headline)
                Spacer()
                Button("Collect all but the first") {
                    for file in group.files.dropFirst() where !model.isCollected(file.path) {
                        model.toggleCollected(file.path, bytes: file.bytes)
                    }
                }
                .disabled(staying < group.files.count)
            }
            ForEach(group.files) { file in
                ItemRow(model: model, path: file.path, bytes: file.bytes,
                        canCollect: staying > 1 || model.isCollected(file.path))
            }
        }
        .card()
    }
}

struct SimilarPhotosView: View {
    let model: AppModel

    var body: some View {
        LoadingPage(state: model.similar, message: "Comparing pictures…", load: model.loadSimilar) { groups in
            if groups.isEmpty {
                ContentUnavailableView("No similar photos", systemImage: "checkmark.circle",
                                       description: Text("Legroom looks at pictures in your folders. For your Photos library, open Photos and choose Duplicates."))
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    PageHeading(title: "Similar photos",
                                text: "Pictures in your folders that look nearly the same and were made within minutes of each other. Look before you choose: only you know which is best.")
                    ForEach(groups) { SimilarCard(model: model, files: $0.files) }
                }
            }
        }
    }
}

private struct SimilarCard: View {
    let model: AppModel
    let files: [UserFile]

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(files) { file in
                    VStack(alignment: .leading, spacing: 6) {
                        Thumbnail(path: file.path)
                        HStack {
                            VStack(alignment: .leading) {
                                Text(file.name).lineLimit(1).truncationMode(.middle)
                                Text(file.bytes.sizeText).font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            RevealButton(model: model, path: file.path)
                            CollectButton(model: model, path: file.path, bytes: file.bytes)
                        }
                    }
                    .frame(width: 210)
                }
            }
        }
        .card()
    }
}

private struct Thumbnail: View {
    let path: String
    @State private var image: CGImage?

    var body: some View {
        RoundedRectangle(cornerRadius: 8).fill(Theme.track)
            .overlay { if let image { Image(decorative: image, scale: 2).resizable().scaledToFit() } }
            .clipShape(.rect(cornerRadius: 8))
            .frame(width: 210, height: 150)
            .task(id: path) { image = await Self.load(path) }
    }

    @concurrent
    private static func load(_ path: String) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 420,
                                        kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
