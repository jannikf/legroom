import LegroomCore
import SwiftUI

/// What the Tidy up page is doing.
enum TidyState {
    case choosing
    case looking(done: Int, total: Int)
    /// Showing which names would be sent.
    case asking(TidyRequest)
    case planning(String)
    case suggested(TidyPlan)
}

enum TidySorter {
    case type, appleIntelligence
    case service(String, cost: Double?)
}

struct TidyPlan {
    var tidier: Tidier?
    let folder: String
    var items: [TidyItem]
    let existing: [String]
    let sorter: TidySorter
    let isSynced: Bool
    /// Code and programs, which can break when they move.
    var delicate: Set<String> = []
    var skipped: Set<String> = []

    var accepted: [TidyItem] { items.filter { $0.destination != .stay && !skipped.contains($0.path) } }
    var folders: [String] {
        Set(items.compactMap {
            switch $0.destination {
            case .folder(let name), .subfolder(_, in: let name): name
            case .stay, .bin: nil
            }
        }).sorted()
    }
    /// Each folder, followed by the ones inside it.
    var destinations: [TidyItem.Destination] {
        folders.flatMap { folder in
            [.folder(folder)] + Set(items.compactMap { if case .subfolder(let name, in: folder) = $0.destination { name } else { nil } })
                .sorted().map { .subfolder($0, in: folder) }
        }
    }
    /// The folder a file is in now, when it was sorted earlier.
    func place(of item: TidyItem) -> String? {
        let place = (item.path as NSString).deletingLastPathComponent
        return place.hasPrefix(folder + "/") ? String(place.dropFirst(folder.count + 1)) : nil
    }
}

extension AppModel {
    func suggestTidying(_ folder: String) {
        guard !isDemo, !isMoving else { return }
        let home = home, defaults = UserDefaults.standard
        let service = defaults.bool(forKey: SettingsKey.openRouter) && OpenRouterKey.exists
            ? FolderPlanner.models.first { $0.id == defaults.string(forKey: SettingsKey.openRouterModel) } ?? FolderPlanner.models[0] : nil
        startTidying {
            let tidier = try Tidier(folder: folder, home: home)
            let (items, existing, synced) = try await Task.detached {
                (try tidier.sortedByRules(tidier.looseFiles()), tidier.existingFolders(),
                 FileManager.default.isUbiquitousItem(at: URL(fileURLWithPath: folder)))
            }.value
            if let service {
                let entries = await Task.detached { FolderPlanner.entries(for: items, in: tidier) }.value
                try Task.checkCancellation()
                if !entries.isEmpty {
                    self.tidy = .asking(TidyRequest(tidier: tidier, folder: folder, loose: items, entries: entries, existing: existing, isSynced: synced, model: service))
                    return nil
                }
            }
            let sorted = try await self.sortOnThisMac(items, again: FolderPlanner.filesInFolders(in: tidier), folders: FolderPlanner.folders(in: tidier), tidier: tidier, existing: existing)
            return TidyPlan(tidier: tidier, folder: folder, items: sorted.0, existing: existing,
                            sorter: sorted.usedAI ? .appleIntelligence : .type, isSynced: synced)
        }
    }

    /// Shows the plan `work` comes up with, or goes `back` to what was asked when it fails.
    func startTidying(planning service: String? = nil, back: TidyRequest? = nil, _ work: @escaping @MainActor () async throws -> TidyPlan?) {
        tidyTask?.cancel()
        tidy = service.map { .planning($0) } ?? .looking(done: 0, total: 0)
        tidyTask = Task {
            do {
                let plan = try await work()
                try Task.checkCancellation()
                if let plan { tidy = .suggested(plan) }
            } catch {
                guard !Task.isCancelled else { return }
                tidy = back.map { .asking($0) } ?? .choosing
                notice = Notice(title: service == nil ? String(localized: "Legroom can’t tidy this folder") : String(localized: "No plan this time"),
                                text: error.localizedDescription)
            }
        }
    }

    /// Groups what belongs together, then sorts the rest one by one. Nothing is sent anywhere.
    func sortOnThisMac(_ items: [TidyItem], again: [TidyItem], folders: [TidyItem] = [], tidier: Tidier, existing: [String]) async throws -> ([TidyItem], usedAI: Bool) {
        let grouped = await Task.detached { await Grouper.group(items, again: again, folders: folders, in: tidier, existing: existing) }.value
        try Task.checkCancellation()
        // What has found a group is settled. The rest is sorted one by one.
        let before = Dictionary(items.map { ($0.path, $0.destination) }) { first, _ in first }
        let settled = grouped.filter { $0.destination != .stay && $0.destination != before[$0.path] }
        let settledPaths = Set(settled.map(\.path))
        var left = items.filter { !settledPaths.contains($0.path) }
        let usesAI = Sorter.availability == .ready, loose = Set(items.map(\.path))
        // "PDFs" doesn't say what a file is about, so a subject is better.
        if usesAI { left += again.filter { Grouper.isVague(tidier.place(of: $0.path)) && !settledPaths.contains($0.path) } }
        let total = left.count { $0.destination == .stay }
        if case .looking = tidy { tidy = .looking(done: 0, total: total) }
        if #available(macOS 26, *), usesAI {
            let sorted = try await Sorter.sort(left, existing: existing) { done in
                Task { @MainActor in
                    if case .looking(let before, _) = self.tidy, done > before { self.tidy = .looking(done: done, total: total) }
                }
            }
            // Those in a folder already only move to a subject.
            return (settled + sorted.filter { loose.contains($0.path) || ($0.destination.path.map { !Grouper.names.contains($0) || Grouper.isSubject($0) } ?? false) }, true)
        }
        return (settled + Sorter.withoutLonelyFolders(tidier.sortedByType(left), existing: existing), false)
    }

    func stopTidying() {
        tidyTask?.cancel()
        tidy = .choosing
    }

    func setDestination(_ destination: TidyItem.Destination, for path: String) {
        guard case .suggested(var plan) = tidy, let index = plan.items.firstIndex(where: { $0.path == path }) else { return }
        // Where it already is, so there's nothing to move.
        plan.items[index].destination = destination.path != nil && plan.place(of: plan.items[index]) == destination.path ? .stay : destination
        plan.skipped.remove(path)
        tidy = .suggested(plan)
    }

    func setSkipped(_ skipped: Bool, _ paths: [String]) {
        guard case .suggested(var plan) = tidy else { return }
        if skipped { plan.skipped.formUnion(paths) } else { plan.skipped.subtract(paths) }
        tidy = .suggested(plan)
    }

    func renameFolder(_ old: TidyItem.Destination, to new: String) {
        let new = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard case .suggested(var plan) = tidy, !new.isEmpty else { return }
        guard Tidier.isUsable(new) else {
            notice = Notice(title: String(localized: "Choose another name"), text: String(localized: "“\(new)” can’t be the name of a folder."))
            return
        }
        for index in plan.items.indices {
            switch (old, plan.items[index].destination) {
            case (.folder(let name), .folder(let folder)) where folder == name: plan.items[index].destination = .folder(new)
            case (.folder(let name), .subfolder(let inner, in: let folder)) where folder == name: plan.items[index].destination = .subfolder(inner, in: new)
            case (.subfolder(_, in: let parent), let destination) where destination == old: plan.items[index].destination = .subfolder(new, in: parent)
            default: break
            }
        }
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
            report(outcome, title: String(localized: "\(outcome.done) items tidied"),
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
            report(outcome, title: String(localized: "\(outcome.done) items put back"), text: String(localized: "They’re where they were before."))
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
        case .asking(let request): TidyConsent(model: model, request: request)
        case .planning(let service):
            VStack(spacing: 14) {
                ProgressView().progressViewStyle(.linear).frame(width: 260)
                Text("\(service) is planning the folders. This can take a minute.").foregroundStyle(.secondary)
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

    @AppStorage(SettingsKey.openRouter) private var usesService = false

    private var explanation: LocalizedStringKey {
        if usesService, OpenRouterKey.exists {
            return "Legroom shows you the names of files and folders first. The ones you agree to are sent to an AI service through OpenRouter, which plans the folders. You can change this in Settings."
        }
        return switch Sorter.availability {
        case .ready: "Legroom groups files that belong together by their names and first pages, and Apple Intelligence suggests a folder for the rest. It all runs on this Mac, so nothing is sent anywhere."
        case .turnedOff: "Legroom groups files that belong together, and sorts the rest by type. Turn on Apple Intelligence in System Settings to sort those by what they’re about too."
        case .preparing: "Legroom groups files that belong together, and sorts the rest by type until Apple Intelligence has been downloaded."
        case .unsupported: "Legroom groups files that belong together, and sorts the rest by type. Nothing is sent anywhere."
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
                    Text(usesService && OpenRouterKey.exists ? "Nothing moves until you accept. Everything in the folder can be suggested a better place, however deep. Code and programs stay in one piece."
                         : "Nothing moves until you accept. Legroom looks in all folders, except code and programs. Files in your own folders only move when their name matches a group, and whole folders can move too.")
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
                Text("\(record.moves.count) items moved").foregroundStyle(.secondary)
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
        let introduction: LocalizedStringKey = switch plan.sorter {
        case .type: "Files that share words are grouped, and the rest is sorted by type. Untick what should stay, or choose another folder."
        case .appleIntelligence: "Files that share words are grouped, and Apple Intelligence sorts the rest. It can get things wrong, so untick what should stay, or choose another folder."
        case .service(let name, let cost?): "Planned by \(name) for $\(String(format: "%.2f", max(cost, 0.01))). It can get things wrong, so untick what should stay, or choose another folder."
        case .service(let name, nil): "Planned by \(name). It can get things wrong, so untick what should stay, or choose another folder."
        }
        VStack(spacing: 0) {
            ResultsScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Suggestions for \(model.shorten(plan.folder))").font(.title2.bold())
                        Text(introduction)
                            .foregroundStyle(.secondary)
                        if plan.isSynced {
                            Label("This folder is in iCloud, so files move on your other devices too.", systemImage: "icloud").font(.callout)
                        }
                    }
                    ForEach(plan.destinations, id: \.self) { destination in
                        let items = plan.items.filter { $0.destination == destination }
                        switch destination {
                        case .folder(let name):
                            TidyGroup(model: model, plan: plan, title: name, symbol: "folder.fill", color: Theme.mint,
                                      renames: plan.existing.contains { $0.caseInsensitiveCompare(name) == .orderedSame } ? nil : destination, items: items)
                        case .subfolder(let name, in: let parent):
                            TidyGroup(model: model, plan: plan, title: name, symbol: "folder.fill", color: Theme.mint,
                                      parent: parent, renames: destination, items: items)
                                .padding(.leading, 28)
                        case .stay, .bin: EmptyView()
                        }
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
                Text(accepted == 1 ? "1 item will move" : "\(accepted) items will move").font(.headline).monospacedDigit()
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
    /// The folder this one goes in.
    var parent: String?
    /// A folder that doesn't exist yet can still get another name.
    var renames: TidyItem.Destination?
    let items: [TidyItem]
    @State private var name = ""
    @FocusState private var isNaming: Bool

    private var canMove: Bool { items.contains { $0.destination != .stay } }

    var body: some View {
        let on = items.count { !plan.skipped.contains($0.path) }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                CabinIcon(symbol: symbol, color: color)
                if renames != nil {
                    TextField("Folder name", text: $name)
                        .textFieldStyle(.plain).font(.headline).frame(maxWidth: 220)
                        .focused($isNaming)
                        .onAppear { name = title }
                        .onSubmit { rename() }
                        .onChange(of: isNaming) { if !isNaming { rename() } }
                        .help("Click to rename")
                    if let parent { Text("in \(parent)").foregroundStyle(.secondary).lineLimit(1) }
                    Text("New").font(.caption.bold()).padding(.horizontal, 7).padding(.vertical, 2)
                        .foregroundStyle(Theme.ink).background(Theme.marigold, in: .capsule)
                } else {
                    Text(title).font(.headline)
                }
                Spacer()
                Text(items.count == 1 ? "1 item" : "\(items.count) items").foregroundStyle(.secondary)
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
        if let renames, name != title { model.renameFolder(renames, to: name) }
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
            if item.isFolder { Image(systemName: "folder.fill").foregroundStyle(.secondary).accessibilityLabel("Folder") }
            Text(item.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
            if let place = plan.place(of: item) { Text("from \(place)").font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            if let reason { Text(reason).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            if plan.delicate.contains(item.path) {
                Text("Code or a program").font(.callout).foregroundStyle(.secondary).help("It may stop working when it moves, so it’s only moved if you tick it.")
            }
            Text(item.isFolder ? String(localized: "Whole folder") : item.bytes.sizeText).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            Menu("Move to") {
                ForEach(Set(plan.folders + plan.existing).sorted(), id: \.self) { name in
                    Button(name) { model.setDestination(.folder(name), for: item.path) }
                }
                ForEach(plan.destinations, id: \.self) { destination in
                    if case .subfolder(let name, in: let parent) = destination {
                        Button("\(parent) › \(name)") { model.setDestination(destination, for: item.path) }
                    }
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
