import LegroomCore
import Security
import SwiftUI

/// The OpenRouter key, in the login keychain and nowhere else.
enum OpenRouterKey {
    private static var query: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "app.legroom.mac.openrouter", kSecAttrAccount: "key"] }

    /// Without reading the key itself.
    static var exists: Bool { SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess }

    static func read() -> String? {
        var found: CFTypeRef?
        guard SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String) -> Bool {
        remove()
        return SecItemAdd(query.merging([kSecValueData: Data(key.utf8), kSecAttrLabel: "Legroom: OpenRouter key"]) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static func remove() { SecItemDelete(query as CFDictionary) }
}

/// Whether there's a key, for the Settings page and the panel to agree on.
@MainActor @Observable
final class OpenRouterKeyStatus {
    static let shared = OpenRouterKeyStatus()
    private(set) var hasKey = false
    let isDemo = CommandLine.arguments.contains("-LegroomDemo")

    func refresh() { hasKey = !isDemo && OpenRouterKey.exists }
}

/// Off until someone turns it on and adds a key.
struct SmarterTidyingSettings: View {
    @AppStorage(SettingsKey.openRouter) private var isOn = false
    @AppStorage(SettingsKey.openRouterModel) private var model = FolderPlanner.models[0].id
    @State private var key = ""
    @State private var isChecking = false
    @State private var problem: String?

    var body: some View {
        let status = OpenRouterKeyStatus.shared
        Toggle(isOn: $isOn) {
            Text("Plan folders with OpenRouter").frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { status.refresh() }
        Text("Tidy up sends names of files and folders to an AI service, never what’s in the files. You see the names first and can leave any out. Legroom asks for services that keep nothing and don’t train on it. To also rule out those that keep requests to prevent abuse, choose “ZDR only” in [OpenRouter’s privacy settings](https://openrouter.ai/settings/privacy). OpenRouter charges your account, usually a few cents each time.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if isOn {
            Divider()
            HStack {
                Text("Model")
                Spacer()
                Picker("Model", selection: $model) { ForEach(FolderPlanner.models) { Text($0.name).tag($0.id) } }
                    .labelsHidden().fixedSize()
            }
            if status.hasKey {
                HStack {
                    Label("Your key is in the keychain", systemImage: "checkmark.circle.fill")
                    Spacer()
                    Button("Remove key") { OpenRouterKey.remove(); status.refresh() }
                }
            } else {
                HStack {
                    SecureField("OpenRouter key", text: $key, prompt: Text("sk-or-…")).textFieldStyle(.roundedBorder).onSubmit(save)
                    Button(isChecking ? "Checking…" : "Save key", action: save)
                        .disabled(isChecking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Link("Create a key at openrouter.ai", destination: URL(string: "https://openrouter.ai/settings/keys")!)
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func save() {
        let entered = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !entered.isEmpty, !isChecking, !OpenRouterKeyStatus.shared.isDemo else { return }
        isChecking = true; problem = nil
        Task {
            defer { isChecking = false }
            do {
                try await FolderPlanner.check(key: entered)
                guard OpenRouterKey.save(entered) else { problem = String(localized: "macOS couldn’t save the key in your keychain."); return }
                key = ""; OpenRouterKeyStatus.shared.refresh()
            } catch { problem = error.localizedDescription }
        }
    }
}

/// What would be sent, waiting for a yes.
struct TidyRequest {
    let tidier: Tidier?
    let folder: String
    let loose: [TidyItem]
    let entries: [FolderPlanner.Entry]
    let existing: [String]
    let isSynced: Bool
    let model: FolderPlanner.Model
    var left: Set<String> = []

    var chosen: [FolderPlanner.Entry] { entries.filter { !left.contains($0.id) } }
    /// A folder's name is part of the path of what's in it. So leaving one out leaves out everything in it,
    /// and sending a file means sending the names of its folders.
    mutating func leaveOut(_ out: Bool, _ paths: Set<String>) {
        if out {
            left.formUnion(entries.map(\.id).filter { id in paths.contains(id) || paths.contains { id.hasPrefix($0 + "/") } })
        } else {
            left.subtract(entries.map(\.id).filter { id in paths.contains(id) || paths.contains { $0.hasPrefix(id + "/") } })
        }
    }
    /// Loose files, then each folder with what's in it, then what's kept whole.
    var sections: [(title: String, entries: [FolderPlanner.Entry])] {
        var order: [String] = [], groups: [String: [FolderPlanner.Entry]] = [:]
        for entry in entries {
            let top = entry.place.split(separator: "/").first.map(String.init) ?? (entry.isClosed ? "/closed" : entry.item.isFolder ? entry.item.name : "")
            if groups[top] == nil { order.append(top) }
            groups[top, default: []].append(entry)
        }
        return (order.filter { $0 != "/closed" } + (groups["/closed"] == nil ? [] : ["/closed"])).map { top in
            (top.isEmpty ? String(localized: "Loose files") : top == "/closed" ? String(localized: "Folders kept whole") : top, groups[top] ?? [])
        }
    }
}

struct TidyConsent: View {
    let model: AppModel
    let request: TidyRequest

    var body: some View {
        let chosen = request.chosen
        VStack(spacing: 0) {
            ResultsScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Send these names?").font(.title2.bold())
                        Text("They go to \(request.model.name) through OpenRouter. Nothing else about your files is sent. Untick anything private or confidential. Loose files you untick are sorted on this Mac, and folders stay as they are.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(request.sections, id: \.title) { section in
                        let paths = section.entries.map(\.id), on = paths.contains { !request.left.contains($0) }
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(section.title).font(.headline)
                                Spacer()
                                Button(on ? "Untick all" : "Tick all") { model.setLeftOut(on, paths) }
                            }
                            ForEach(section.entries) { entry in
                                Toggle(isOn: Binding(get: { !request.left.contains(entry.id) }, set: { model.setLeftOut(!$0, [entry.id]) })) {
                                    HStack(spacing: 6) {
                                        if entry.item.isFolder { Image(systemName: "folder.fill").foregroundStyle(.secondary).accessibilityLabel("Folder") }
                                        Text(entry.item.name).lineLimit(1).truncationMode(.middle)
                                        if entry.isClosed { Text("What’s in it isn’t sent").font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                                    }
                                    .padding(.leading, CGFloat(max(0, entry.place.split(separator: "/").count - 1)) * 18)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                }
            }
            HStack(spacing: 12) {
                Text("\(chosen.count) of \(request.entries.count) names").font(.headline).monospacedDigit()
                Spacer()
                Button("Cancel") { model.stopTidying() }.keyboardShortcut(.cancelAction)
                Button("Sort on this Mac instead") { model.sortHere(request) }
                Button("Send \(chosen.count) names") { model.sendNames(request) }
                    .buttonStyle(CabinButtonStyle())
                    .disabled(chosen.isEmpty || chosen.count > FolderPlanner.limit)
                    .opacity(chosen.isEmpty || chosen.count > FolderPlanner.limit ? 0.4 : 1)
                    .help(chosen.count > FolderPlanner.limit ? "Legroom can send up to \(FolderPlanner.limit) names at a time." : "")
            }
            .padding(.horizontal, ResultsLayout.inset).padding(.vertical, 12)
            .background(Theme.surface)
            .overlay(alignment: .top) { Divider() }
        }
    }
}

extension AppModel {
    func setLeftOut(_ out: Bool, _ paths: [String]) {
        guard case .asking(var request) = tidy else { return }
        request.leaveOut(out, Set(paths))
        tidy = .asking(request)
    }

    func sortHere(_ request: TidyRequest) {
        guard let tidier = request.tidier, !isDemo else { return }
        startTidying {
            let items = try await self.sortOnThisMac(request.loose, again: FolderPlanner.filesInFolders(in: tidier), folders: FolderPlanner.folders(in: tidier), tidier: tidier, existing: request.existing)
            return TidyPlan(tidier: tidier, folder: request.folder, items: items.0, existing: request.existing,
                            sorter: items.usedAI ? .appleIntelligence : .type, isSynced: request.isSynced)
        }
    }

    func sendNames(_ request: TidyRequest) {
        guard let tidier = request.tidier, !isDemo else { return }
        guard let key = OpenRouterKey.read() else {
            notice = Notice(title: String(localized: "Legroom couldn’t read your OpenRouter key"), text: String(localized: "Add it again in Settings."))
            return
        }
        let chosen = request.chosen, sent = Set(chosen.map(\.id))
        let language = Locale(identifier: "en").localizedString(forLanguageCode: Bundle.main.preferredLocalizations.first ?? "en") ?? "English"
        startTidying(planning: request.model.name, back: request) {
            // Existing folders that were left out aren't matched either, so they stay out of it completely.
            let known = Set(chosen.filter(\.item.isFolder).map(\.item.name)).union(Grouper.names)
            let answer = try await FolderPlanner.plan(chosen, existing: request.existing.filter(known.contains), model: request.model.id, key: key, language: language)
            let placed = Set(answer.items.map(\.path))
            let here = try await self.sortOnThisMac(request.loose.filter { !sent.contains($0.path) }, again: [], tidier: tidier, existing: request.existing)
            // Loose files the service had no place for.
            let staying = request.loose.filter { sent.contains($0.path) && !placed.contains($0.path) }.map { item in var item = item; item.destination = .stay; return item }
            var plan = TidyPlan(tidier: tidier, folder: request.folder, items: answer.items + here.0 + staying, existing: request.existing,
                                sorter: .service(request.model.name, cost: answer.cost), isSynced: request.isSynced)
            plan.delicate = Set(chosen.filter(\.isDelicate).map(\.id))
            plan.skipped = plan.delicate.intersection(placed)
            return plan
        }
    }
}
