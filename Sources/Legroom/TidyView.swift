import LegroomCore
import SwiftUI

/// What the Tidy up page is doing.
enum TidyState {
    case choosing
    case looking(done: Int, total: Int)
    case suggested(TidyPlan)
}

struct TidyPlan {
    var tidier: Tidier?
    let folder: String
    var items: [TidyItem]
    let existing: [String]
    let usedAI: Bool
    let isSynced: Bool
    var skipped: Set<String> = []

    var accepted: [TidyItem] { items.filter { $0.destination != .stay && !skipped.contains($0.path) } }
    var folders: [String] {
        Set(items.compactMap { if case .folder(let name) = $0.destination { name } else { nil } }).sorted()
    }
}

extension AppModel {
    func suggestTidying(_ folder: String) {
        guard !isDemo, !isMoving else { return }
        let home = home
        tidyTask?.cancel()
        tidy = .looking(done: 0, total: 0)
        tidyTask = Task {
            do {
                let tidier = try Tidier(folder: folder, home: home)
                let (items, existing, synced) = try await Task.detached {
                    (try tidier.sortedByRules(tidier.looseFiles()), tidier.existingFolders(),
                     FileManager.default.isUbiquitousItem(at: URL(fileURLWithPath: folder)))
                }.value
                let total = items.count { $0.destination == .stay }
                tidy = .looking(done: 0, total: total)
                var sorted: [TidyItem]?
                if #available(macOS 26, *), Sorter.availability == .ready {
                    sorted = try await Sorter.sort(items, existing: existing) { done in
                        Task { @MainActor in
                            if case .looking(let before, _) = self.tidy, done > before { self.tidy = .looking(done: done, total: total) }
                        }
                    }
                }
                try Task.checkCancellation()
                tidy = .suggested(TidyPlan(tidier: tidier, folder: folder,
                                           items: sorted ?? Sorter.withoutLonelyFolders(tidier.sortedByType(items), existing: existing),
                                           existing: existing, usedAI: sorted != nil, isSynced: synced))
            } catch {
                guard !Task.isCancelled else { return }
                tidy = .choosing
                notice = Notice(title: String(localized: "Legroom can’t tidy this folder"), text: error.localizedDescription)
            }
        }
    }

    func stopTidying() {
        tidyTask?.cancel()
        tidy = .choosing
    }

    func setDestination(_ destination: TidyItem.Destination, for path: String) {
        guard case .suggested(var plan) = tidy, let index = plan.items.firstIndex(where: { $0.path == path }) else { return }
        plan.items[index].destination = destination
        plan.skipped.remove(path)
        tidy = .suggested(plan)
    }

    func setSkipped(_ skipped: Bool, _ paths: [String]) {
        guard case .suggested(var plan) = tidy else { return }
        if skipped { plan.skipped.formUnion(paths) } else { plan.skipped.subtract(paths) }
        tidy = .suggested(plan)
    }

    func renameFolder(_ old: String, to new: String) {
        let new = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard case .suggested(var plan) = tidy, new != old, !new.isEmpty else { return }
        guard Tidier.isUsable(new) else {
            notice = Notice(title: String(localized: "Choose another name"), text: String(localized: "“\(new)” can’t be the name of a folder."))
            return
        }
        for index in plan.items.indices where plan.items[index].destination == .folder(old) { plan.items[index].destination = .folder(new) }
        tidy = .suggested(plan)
    }

    func acceptTidying() {
        guard case .suggested(let plan) = tidy, let tidier = plan.tidier, !isMoving, !isDemo else { return }
        isMoving = true
        let items = plan.accepted, archive = archive
        Task {
            defer { isMoving = false }
            let (record, outcome) = await Task.detached {
                let result = tidier.apply(items)
                // Saved right away, so it can be undone even if Legroom quits.
                if !result.record.moves.isEmpty { try? archive.keep(result.record) }
                return result
            }.value
            if !record.moves.isEmpty { lastTidy = record }
            // Other pages may list files where they no longer are.
            forgetPages()
            tidy = .choosing
            report(outcome, title: String(localized: "\(outcome.done) files tidied"),
                   text: String(localized: "Nothing was deleted. You can put everything back from this page."))
        }
    }

    func undoTidying() {
        guard let record = lastTidy, !isMoving, !isDemo else { return }
        isMoving = true
        let archive = archive
        Task {
            defer { isMoving = false }
            let (left, outcome) = await Task.detached {
                let result = Tidier.undo(record)
                try? archive.keep(result.left.moves.isEmpty ? nil : result.left)
                return result
            }.value
            lastTidy = left.moves.isEmpty ? nil : left
            forgetPages()
            report(outcome, title: String(localized: "\(outcome.done) files put back"), text: String(localized: "They’re where they were before."))
        }
    }

    private func report(_ outcome: TidyOutcome, title: String, text: String) {
        guard let failure = outcome.failures.min(by: { $0.key < $1.key }) else {
            notice = Notice(title: title, text: text)
            return
        }
        notice = Notice(title: String(localized: "\(title), \(outcome.failures.count) couldn’t be moved"),
                        text: "\((failure.key as NSString).lastPathComponent): \(failure.value)")
    }
}

struct TidyView: View {
    let model: AppModel

    var body: some View {
        switch model.tidy {
        case .choosing: TidyStart(model: model)
        case .looking(let done, let total):
            VStack(spacing: 14) {
                ProgressView(value: total > 0 ? Double(done) / Double(total) : nil).progressViewStyle(.linear).frame(width: 260)
                Text(total > 0 ? "Reading \(done) of \(total) files…" : "Looking through the folder…").foregroundStyle(.secondary).monospacedDigit()
                Button("Cancel") { model.stopTidying() }.keyboardShortcut(.cancelAction)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .suggested(let plan): TidySuggestions(model: model, plan: plan)
        }
    }
}

private struct TidyStart: View {
    let model: AppModel
    @State private var choosing = false

    private struct Place: Identifiable { let id: String, title: LocalizedStringKey, symbol: String, color: Color }
    private let places = [Place(id: "Downloads", title: "Downloads", symbol: "arrow.down.circle.fill", color: Theme.sky),
                          Place(id: "Documents", title: "Documents", symbol: "doc.on.doc.fill", color: Theme.mint),
                          Place(id: "Desktop", title: "Desktop", symbol: "menubar.dock.rectangle", color: Theme.peach)]

    private var explanation: LocalizedStringKey {
        switch Sorter.availability {
        case .ready: "Apple Intelligence reads the names and first lines of loose files, and suggests a folder for each. It runs on this Mac, so nothing is sent anywhere."
        case .turnedOff: "Turn on Apple Intelligence in System Settings to sort files by what they’re about. Without it, Legroom sorts them by type."
        case .preparing: "Apple Intelligence is still being downloaded. Until it’s ready, Legroom sorts files by type."
        case .unsupported: "Legroom sorts files by type. Sorting them by what they’re about takes macOS 26 and a Mac with Apple Intelligence."
        }
    }

    var body: some View {
        ResultsScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let last = model.lastTidy { LastTidyCard(record: last, busy: model.isMoving, shorten: model.shorten) { model.undoTidying() } }
                VStack(alignment: .leading, spacing: 14) {
                    Text("Which folder needs tidying?").font(.title2.bold())
                    Text(explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        ForEach(places) { place in
                            Button { model.suggestTidying(model.home + "/" + place.id) } label: {
                                HStack(spacing: 10) {
                                    CabinIcon(symbol: place.symbol, color: place.color)
                                    Text(place.title).font(.headline)
                                    Spacer(minLength: 0)
                                }
                                .padding(12)
                                .background(Theme.workspace, in: .rect(cornerRadius: 14))
                                .contentShape(.rect(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Button("Choose another folder…") { choosing = true }
                    Text("Nothing moves until you accept. Folders and what’s in them stay as they are.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .disabled(model.isMoving)
                .card()
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.suggestTidying(url.path) }
        }
    }
}

private struct LastTidyCard: View {
    let record: TidyRecord
    let busy: Bool
    let shorten: (String) -> String
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CabinIcon(symbol: "arrow.uturn.backward", color: Theme.lavender)
            VStack(alignment: .leading, spacing: 2) {
                Text("You tidied \(shorten(record.folder)) \(record.date.agoText)").font(.headline)
                Text("\(record.moves.count) files moved").foregroundStyle(.secondary)
            }
            Spacer()
            Button("Put everything back", action: undo).disabled(busy)
        }
        .card()
    }
}

private struct TidySuggestions: View {
    let model: AppModel
    let plan: TidyPlan

    var body: some View {
        let accepted = plan.accepted.count
        VStack(spacing: 0) {
            ResultsScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Suggestions for \(model.shorten(plan.folder))").font(.title2.bold())
                        Text(plan.usedAI ? "Apple Intelligence can get things wrong. Untick what should stay, or choose another folder for a file."
                                         : "Sorted by type. Untick what should stay, or choose another folder for a file.")
                            .foregroundStyle(.secondary)
                        if plan.isSynced {
                            Label("This folder is in iCloud, so files move on your other devices too.", systemImage: "icloud").font(.callout)
                        }
                    }
                    ForEach(plan.folders, id: \.self) { name in
                        TidyGroup(model: model, plan: plan, title: name, symbol: "folder.fill", color: Theme.mint,
                                  isNew: !plan.existing.contains { $0.caseInsensitiveCompare(name) == .orderedSame },
                                  items: plan.items.filter { $0.destination == .folder(name) })
                    }
                    let leaving = plan.items.filter { if case .bin = $0.destination { true } else { false } }
                    if !leaving.isEmpty {
                        TidyGroup(model: model, plan: plan, title: String(localized: "To the Bin"), symbol: "trash.fill", color: Theme.peach, items: leaving)
                    }
                    let staying = plan.items.filter { $0.destination == .stay }
                    if !staying.isEmpty {
                        TidyGroup(model: model, plan: plan, title: String(localized: "Stay where they are"), symbol: "pin.fill", color: Theme.sky, items: staying)
                    }
                    if plan.items.isEmpty {
                        ContentUnavailableView("Already tidy", systemImage: "checkmark.circle", description: Text("There are no loose files in this folder."))
                    }
                }
            }
            HStack(spacing: 12) {
                Text(accepted == 1 ? "1 file will move" : "\(accepted) files will move").font(.headline).monospacedDigit()
                Spacer()
                Button("Start over") { model.stopTidying() }
                Button("Accept suggestions") { model.acceptTidying() }
                    .buttonStyle(CabinButtonStyle())
                    .disabled(accepted == 0)
                    .opacity(accepted == 0 ? 0.4 : 1)
            }
            .disabled(model.isMoving)
            .padding(.horizontal, ResultsLayout.inset).padding(.vertical, 12)
            .background(Theme.surface)
            .overlay(alignment: .top) { Divider() }
        }
    }
}

private struct TidyGroup: View {
    let model: AppModel
    let plan: TidyPlan
    let title: String
    let symbol: String
    let color: Color
    /// A folder that doesn't exist yet can still get another name.
    var isNew = false
    let items: [TidyItem]
    @State private var name = ""
    @FocusState private var isNaming: Bool

    private var canMove: Bool { items[0].destination != .stay }

    var body: some View {
        let on = items.count { !plan.skipped.contains($0.path) }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                CabinIcon(symbol: symbol, color: color)
                if isNew {
                    TextField("Folder name", text: $name)
                        .textFieldStyle(.plain).font(.headline).frame(maxWidth: 220)
                        .focused($isNaming)
                        .onAppear { name = title }
                        .onSubmit { rename() }
                        .onChange(of: isNaming) { if !isNaming { rename() } }
                        .help("Click to rename")
                    Text("New").font(.caption.bold()).padding(.horizontal, 7).padding(.vertical, 2)
                        .foregroundStyle(Theme.ink).background(Theme.marigold, in: .capsule)
                } else {
                    Text(title).font(.headline)
                }
                Spacer()
                Text(items.count == 1 ? "1 file" : "\(items.count) files").foregroundStyle(.secondary)
                if canMove {
                    Button(on > 0 ? "Untick all" : "Tick all") { model.setSkipped(on > 0, items.map(\.path)) }
                }
            }
            ForEach(items) { TidyRow(model: model, plan: plan, item: $0) }
        }
        .card()
    }

    private func rename() {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { name = title }
        model.renameFolder(title, to: name)
    }
}

private struct TidyRow: View {
    let model: AppModel
    let plan: TidyPlan
    let item: TidyItem

    private var reason: String? {
        guard case .bin(let reason) = item.destination else { return nil }
        return switch reason {
        case .copy(let original): String(localized: "Same as “\(original)”")
        case .oldInstaller: String(localized: "Installer, over a month old")
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            if item.destination != .stay {
                Toggle("Move \(item.name)", isOn: Binding(get: { !plan.skipped.contains(item.path) }, set: { model.setSkipped(!$0, [item.path]) }))
                    .labelsHidden()
            }
            Text(item.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
            if let reason { Text(reason).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            Text(item.bytes.sizeText).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            Menu("Move to") {
                ForEach(Set(plan.folders + plan.existing).sorted(), id: \.self) { name in
                    Button(name) { model.setDestination(.folder(name), for: item.path) }
                }
                if item.destination != .stay {
                    Divider()
                    Button("Leave it here") { model.setDestination(.stay, for: item.path) }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            RevealButton(model: model, path: item.path)
        }
    }
}
