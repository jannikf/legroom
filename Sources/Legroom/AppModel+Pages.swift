import AppKit
import LegroomCore
import UserNotifications

/// Something a page works out when it's opened.
enum Loadable<Value: Sendable>: Sendable {
    case idle, loading, failed(String), loaded(Value)

    var value: Value? { if case .loaded(let value) = self { value } else { nil } }
    var isIdle: Bool { if case .idle = self { true } else { false } }
}

struct AppsPageData: Sendable {
    var apps: [InstalledApp]
    var orphans: [FileNode]
}

struct DeveloperPageData: Sendable {
    var simulators: [Simulator]
    var projects: [ProjectDependencies]
    var docker: [DockerUsage]
    var dockerNote: String?
}

struct CollectedItem: Identifiable, Hashable {
    let path: String
    let bytes: Int64
    var id: String { path }
}

extension AppModel {
    // MARK: Loading pages

    func forgetPages() {
        largeFiles = .idle
        duplicates = .idle
        similar = .idle
        apps = .idle
        developer = .idle
        collected = []
    }

    func loadLargeFiles() async {
        let home = home
        await load(\.largeFiles) { try LargeFile.find(in: FileIndex(home: home).files(atLeast: 5_000_000), home: home) }
    }

    func loadDuplicates() async {
        let home = home
        await load(\.duplicates) { try DuplicateGroup.find(in: FileIndex(home: home).files(atLeast: 1_000_000), home: home) }
    }

    func loadSimilar() async {
        let home = home
        await load(\.similar) { try SimilarPhotos.find(in: FileIndex(home: home).files(atLeast: 100_000, includingRepositories: false)) }
    }

    func loadApps() async {
        guard let tree = root else { return }
        let home = home
        await load(\.apps) {
            let apps = InstalledApp.all(home: home, tree: tree).filter { $0.bundleID != Bundle.main.bundleIdentifier }
            let orphans = Leftovers(home: home, apps: apps).orphans(in: tree) {
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
            }
            return AppsPageData(apps: apps, orphans: orphans)
        }
    }

    func loadDeveloper() async {
        guard let tree = root else { return }
        let home = home
        await load(\.developer) {
            var data = DeveloperPageData(simulators: [], projects: ProjectDependencies.find(in: tree, home: home), docker: [], dockerNote: nil)
            if Simulators.isAvailable { data.simulators = try Simulators.list() }
            if Docker.isInstalled {
                do { data.docker = try Docker.usage() } catch {
                    data.dockerNote = String(localized: "Start Docker to see what’s in it.")
                }
            }
            return data
        }
    }

    private func load<Value: Sendable>(_ page: ReferenceWritableKeyPath<AppModel, Loadable<Value>>,
                                       _ work: @escaping @Sendable () throws -> Value) async {
        guard self[keyPath: page].isIdle, !isDemo else { return }
        self[keyPath: page] = .loading
        let task = Task.detached(priority: .userInitiated) { try work() }
        do {
            // Leaving the page stops the work.
            let value = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            self[keyPath: page] = .loaded(value)
        } catch is CancellationError {
            self[keyPath: page] = .idle
        } catch {
            self[keyPath: page] = .failed(error.localizedDescription)
        }
    }

    // MARK: Collector

    var collectedBytes: Int64 {
        let kept = Set(Cleaner.withoutNested(collected.map(\.path)))
        return collected.filter { kept.contains($0.path) }.reduce(0) { $0 + $1.bytes }
    }

    func isCollected(_ path: String) -> Bool { collected.contains { $0.path == path } }

    /// Why this can't be collected, or nil if it can.
    func refusal(for path: String) -> String? {
        if isDemo { return nil }
        do { try Cleaner(home: home).checkPicked(path); return nil } catch { return error.explanation }
    }

    func toggleCollected(_ path: String, bytes: Int64) {
        if let index = collected.firstIndex(where: { $0.path == path }) {
            collected.remove(at: index)
        } else if let reason = refusal(for: path) {
            notice = Notice(title: String(localized: "This has to stay"), text: reason)
        } else {
            collected.append(CollectedItem(path: path, bytes: bytes))
        }
    }

    func moveCollected() {
        let paths = Set(collected.map(\.path))
        // Another copy has to be there, unchanged, at the moment the others go.
        for group in duplicates.value ?? [] where group.files.contains(where: { paths.contains($0.path) }) {
            guard group.isSafe(removing: paths) else {
                notice = Notice(title: String(localized: "Nothing was moved"),
                                text: String(localized: "“\(group.files[0].name)” has changed, or no copy of it would be left. Keep at least one, or scan again."))
                return
            }
        }
        let title = collected.count == 1 ? (collected[0].path as NSString).lastPathComponent
                                         : String(localized: "\(collected.count) items you picked")
        moveToBin(collected, title: title)
    }

    func moveToBin(_ items: [CollectedItem], title: String, first: String? = nil) {
        guard !isMoving, clearing == nil, !isDemo, !items.isEmpty else { return }
        isMoving = true
        let home = home, paths = items.map(\.path)
        Task {
            defer { isMoving = false }
            let outcome = await Task.detached { Cleaner(home: home).moveToBin(paths, first: first) }.value
            let gone = Set(outcome.cleared)
            let bytes = items.filter { gone.contains($0.path) }.reduce(0) { $0 + $1.bytes }
            if !gone.isEmpty { log(title, bytes: bytes, toBin: true) }
            removeFromPages(gone)
            if var tree = root {
                for path in gone { tree = tree.updating(path, with: nil) }
                try? showChanged(tree)
            }
            if let failure = outcome.failures.min(by: { $0.key < $1.key }) {
                notice = Notice(title: String(localized: "\(outcome.failures.count) of \(gone.count + outcome.failures.count) couldn’t be moved"),
                                text: "\((failure.key as NSString).abbreviatingWithTildeInPath): \(failure.value)")
            } else {
                notice = Notice(title: String(localized: "Moved to the Bin"),
                                text: String(localized: "The space is freed when you empty the Bin. Until then you can put it back."))
            }
        }
    }

    private func removeFromPages(_ gone: Set<String>) {
        func isGone(_ path: String) -> Bool {
            gone.contains(path) || gone.contains { path.hasPrefix($0 + "/") }
        }
        collected.removeAll { isGone($0.path) }
        if let files = largeFiles.value { largeFiles = .loaded(files.filter { !isGone($0.file.path) }) }
        if let groups = duplicates.value {
            duplicates = .loaded(groups.compactMap { group in
                let left = group.files.filter { !isGone($0.path) }
                return left.count > 1 ? DuplicateGroup(files: left, id: group.id) : nil
            })
        }
        if let groups = similar.value {
            similar = .loaded(groups.compactMap { group in
                let left = group.files.filter { !isGone($0.path) }
                return left.count > 1 ? SimilarPhotos(files: left) : nil
            })
        }
        if var data = apps.value {
            data.apps.removeAll { isGone($0.path) }
            data.orphans.removeAll { isGone($0.path) }
            apps = .loaded(data)
        }
        if var data = developer.value {
            data.projects.removeAll { isGone($0.path) }
            developer = .loaded(data)
        }
    }

    // MARK: Apps

    /// The app and what it leaves behind, with sizes.
    func partsToRemove(of app: InstalledApp) async -> [CollectedItem] {
        let all = apps.value?.apps ?? [app], home = home, tree = root
        if isDemo { return [CollectedItem(path: app.path, bytes: app.bytes)] }
        return await Task.detached {
            var items = [CollectedItem(path: app.path, bytes: app.bytes)]
            for path in Leftovers(home: home, apps: all).paths(for: app) {
                var bytes = tree?.node(at: path)?.bytes
                if bytes == nil { bytes = try? await DiskScanner(root: path, displayRoot: path).scan().root.bytes }
                items.append(CollectedItem(path: path, bytes: bytes ?? 0))
            }
            return items
        }.value
    }

    func uninstall(_ app: InstalledApp, parts: [CollectedItem]) {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty else {
            notice = Notice(title: String(localized: "Quit \(app.name) first"), text: String(localized: "It can’t be removed while it’s open."))
            return
        }
        moveToBin(parts, title: app.name, first: parts.contains { $0.path == app.path } ? app.path : nil)
    }

    // MARK: Developer

    func erase(_ simulator: Simulator) {
        runTool(simulator.name, measuring: home + "/Library/Developer/CoreSimulator/Devices") { try Simulators.erase(simulator.id) }
    }

    func prune(_ what: Docker.Prune) {
        runTool(what == .images ? String(localized: "Docker images") : String(localized: "Docker build cache"),
                measuring: home + "/Library/Containers/com.docker.docker") { try Docker.prune(what) }
    }

    func deleteSnapshot(_ date: String) {
        guard !isDemo else { return }
        Task {
            do {
                try await Task.detached { try LocalSnapshots.delete(date) }.value
            } catch {
                notice = Notice(title: String(localized: "The snapshot is still there"), text: error.localizedDescription)
            }
            await refreshHiddenSpace()
            if let tree = root { try? showChanged(tree) }
        }
    }

    private func runTool(_ title: String, measuring path: String, _ work: @escaping @Sendable () throws -> Void) {
        guard !isMoving, clearing == nil, !isDemo else { return }
        isMoving = true
        Task {
            defer { isMoving = false }
            do {
                try await Task.detached(operation: work).value
                let before = root?.node(at: path)?.bytes ?? 0
                let left = try? await DiskScanner(root: path, displayRoot: path).scan().root
                let freed = max(0, before - (left?.bytes ?? before))
                if let left, let tree = root { try? showChanged(tree.updating(path, with: left)) }
                log(title, bytes: freed, toBin: false)
                notice = Notice(title: String(localized: "\(title): done"),
                                text: freed > 0 ? String(localized: "\(freed.sizeText) freed.")
                                                : String(localized: "The disk space may take a while to come back."))
                developer = .idle
                await loadDeveloper()
            } catch {
                notice = Notice(title: String(localized: "\(title) couldn’t be cleared"), text: error.localizedDescription)
            }
        }
    }

    // MARK: Growth and history

    func remember(_ tree: FileNode) async {
        guard let usage else { return }
        let record = ScanRecord(root: tree, free: usage.free), archive = archive
        records = await Task.detached {
            let earlier = archive.records()
            try? archive.save(record)
            return earlier
        }.value
        comparedWith = records.first?.date
        await refreshHiddenSpace()
    }

    func compare() {
        guard let root, let record = records.first(where: { $0.date == comparedWith }) else { growth = []; return }
        growth = Growth.between(record, root)
    }

    private func refreshHiddenSpace() async {
        snapshots = await Task.detached { LocalSnapshots.dates() }.value
    }

    func log(_ title: String, bytes: Int64, toBin: Bool) {
        let item = ClearedItem(title: title, bytes: bytes, toBin: toBin)
        cleared.insert(item, at: 0)
        try? archive.add(item)
    }

    // MARK: Free space

    var isLowOnSpace: Bool {
        guard let usage else { return false }
        return usage.available < Int64(UserDefaults.standard.integer(forKey: SettingsKey.warnBelowGB)) * 1_000_000_000
    }

    /// What has grown most, as the likely reason.
    var likelyCause: Growth? { growth.first { $0.change > 0 } }

    func watchFreeSpace() {
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self else { return }
                if let current = try? VolumeUsage.current() { setUsage(current) }
                guard UserDefaults.standard.bool(forKey: SettingsKey.menuBar) else { continue }
                if isLowOnSpace, !warnedAboutSpace, let usage {
                    SpaceWarning.send(available: usage.available, cause: likelyCause)
                }
                warnedAboutSpace = isLowOnSpace
            }
        }
    }
}

enum SpaceWarning {
    static func send(available: Int64, cause: Growth?) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "\(available.sizeText) left on your Mac")
        content.body = cause.map { String(localized: "\(($0.path as NSString).lastPathComponent) grew by \($0.change.sizeText) between your last scans.") }
            ?? String(localized: "Open Legroom to see what’s taking the space.")
        let request = UNNotificationRequest(identifier: "low-space", content: content, trigger: nil)
        Task {
            // Asked the first time there's something to say. After that macOS remembers the answer.
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
            try? await center.add(request)
        }
    }
}
