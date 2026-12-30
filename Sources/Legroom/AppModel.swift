import AppKit
import LegroomCore
import Observation

enum SettingsKey {
    static let autoUpdate = "autoUpdate"
    static let lastUpdateCheck = "lastUpdateCheck"
    static let skippedUpdateVersion = "skippedUpdateVersion"
    static let updatedFrom = "updatedFrom"
    static let menuBar = "showsInMenuBar"
    static let menuBarShowsSpace = "menuBarShowsSpace"
    static let warnBelowGB = "warnBelowGB"
    static let openRouter = "plansWithOpenRouter"
    static let openRouterModel = "openRouterModel"
}

/// The last scan, and what can be done about it.
@MainActor @Observable
final class AppModel {
    enum Phase { case welcome, scanning, ready }

    struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let text: String
    }

    private(set) var phase = Phase.welcome
    private(set) var root: FileNode?
    private(set) var blocked: [String] = []
    private(set) var breakdown: Breakdown?
    private(set) var usage: VolumeUsage?
    private(set) var findings: [Finding] = []
    private(set) var scannedAt = Date.now
    private(set) var scannedFiles = 0
    private(set) var scannedBytes: Int64 = 0
    /// The rule being cleared right now.
    private(set) var clearing: Rule.ID?
    private(set) var hasFullDiskAccess = false
    var notice: Notice?
    /// The page the window shows. The menu bar can change it too.
    var page = Page(rawValue: UserDefaults.standard.string(forKey: "LegroomPage") ?? "") ?? .overview

    // What the other pages show. Each is worked out the first time its page is opened.
    var largeFiles = Loadable<[LargeFile]>.idle
    var duplicates = Loadable<[DuplicateGroup]>.idle
    var similar = Loadable<[SimilarPhotos]>.idle
    var apps = Loadable<AppsPageData>.idle
    var developer = Loadable<DeveloperPageData>.idle

    /// Things set aside to go to the Bin together.
    var collected: [CollectedItem] = []
    var isMoving = false

    var tidy = TidyState.choosing
    var lastTidy: TidyRecord?
    var looseDownloads: Int?
    @ObservationIgnored var tidyTask: Task<Void, Never>?

    var records: [ScanRecord] = []
    var growth: [Growth] = []
    /// The scan "What grew?" compares with.
    var comparedWith: Date? { didSet { compare() } }
    var cleared: [ClearedItem] = []
    var snapshots: [String] = []
    var warnedAboutSpace = false
    let archive: Archive

    /// Made-up data, for screenshots. Nothing can be cleared.
    let isDemo: Bool
    let home: String
    private var scanTask: Task<Void, Never>?
    /// Measuring again in the background, while the last scan stays in view.
    private(set) var isRefreshing = false
    private var refreshTask: Task<Void, Never>?
    private var hadFullAccess = false
    private var saving: Task<Void, Never>?

    init(isDemo: Bool = CommandLine.arguments.contains("-LegroomDemo"), archive: Archive = Archive()) {
        self.archive = archive
        self.isDemo = isDemo
        home = isDemo ? "/Users/sam" : NSHomeDirectory()
        refreshAccess()
        if isDemo {
            showDemo()
        } else {
            records = archive.records()
            cleared = archive.clearedItems()
            lastTidy = archive.lastTidy()
            usage = try? VolumeUsage.current()
            showLastScan()
            watchFreeSpace()
        }
    }

    func refreshAccess() {
        guard !isDemo else { return }
        hasFullDiskAccess = FullDiskAccess.isOn(home: home)
    }

    func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }

    // MARK: Scanning

    func startScan() {
        guard phase != .scanning, clearing == nil, !isMoving, !isDemo else { return }
        refreshAccess()
        refreshTask?.cancel()
        phase = .scanning
        scannedFiles = 0
        scannedBytes = 0
        let progress = ScanProgress()
        scanTask = Task {
            let ticker = Task {
                while !Task.isCancelled {
                    scannedFiles = progress.files
                    scannedBytes = progress.bytes
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
            defer { ticker.cancel() }
            do {
                let access = hasFullDiskAccess
                let scan = try await DiskScanner().scan(progress: progress)
                try Task.checkCancellation()
                blocked = scan.blocked
                scannedAt = .now
                hadFullAccess = access
                try show(scan.root)
                forgetPages()
                await remember(scan.root)
                saveScan()
            } catch {
                if !(error is CancellationError) {
                    notice = Notice(title: String(localized: "The scan didn’t finish"), text: error.localizedDescription)
                }
                phase = root == nil ? .welcome : .ready
            }
        }
    }

    func cancelScan() { scanTask?.cancel() }

    /// What was measured last time, until there's something newer.
    private func showLastScan() {
        guard let last = archive.lastScan() else { return }
        blocked = last.blocked
        scannedAt = last.date
        hadFullAccess = last.hadFullAccess
        guard (try? show(last.root)) != nil else { return }
        // Those since are of the same scan.
        records.removeAll { $0.date >= last.date }
        comparedWith = last.comparedWith
    }

    /// Measures again when the scan in view is over an hour old. Without Full Disk Access macOS would ask
    /// about folders, so then it's only done when asked for.
    func refreshIfOld() {
        guard phase == .ready, !isRefreshing, clearing == nil, !isMoving, !isDemo, let start = root else { return }
        refreshAccess()
        guard hasFullDiskAccess, !hadFullAccess || -scannedAt.timeIntervalSinceNow > 3600 else { return }
        isRefreshing = true
        refreshTask = Task(priority: .utility) {
            defer { isRefreshing = false }
            guard let scan = try? await DiskScanner().scan(), !Task.isCancelled,
                  // Something was cleared or moved in the meantime, so this may be from before that.
                  root === start, phase == .ready, clearing == nil, !isMoving else { return }
            blocked = scan.blocked
            scannedAt = .now
            hadFullAccess = true
            guard (try? show(scan.root)) != nil else { return }
            // One a day is enough to compare with, or the older ones would soon be gone.
            if -(archive.records().first?.date ?? .distantPast).timeIntervalSinceNow > 86_400 { await remember(scan.root) } else { compare() }
            saveScan()
        }
    }

    /// One after the other, so the newest is what's kept.
    private func saveScan() {
        guard !isDemo, let root else { return }
        let scan = SavedScan(root: root, blocked: blocked, date: scannedAt, hadFullAccess: hadFullAccess, comparedWith: comparedWith)
        let archive = archive, earlier = saving
        saving = Task.detached(priority: .utility) {
            await earlier?.value
            try? archive.keep(scan)
        }
    }

    /// After something was cleared or moved to the Bin.
    func showChanged(_ tree: FileNode) throws {
        try show(tree)
        saveScan()
    }

    func setUsage(_ current: VolumeUsage) { if usage != current { usage = current } }

    func show(_ tree: FileNode) throws {
        let current = try VolumeUsage.current()
        root = tree
        usage = current
        breakdown = Breakdown(scan: ScanResult(root: tree, blocked: blocked), usage: current, home: home)
        findings = Finding.all(in: tree, home: home)
        phase = .ready
    }

    // MARK: Clearing

    /// Names of the apps that have to be closed before this can be cleared.
    func appsToClose(for rule: Rule) -> [String] {
        rule.closeFirst.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
            .compactMap(\.localizedName)
    }

    func clear(_ finding: Finding) {
        guard phase == .ready, clearing == nil, !isMoving, !isDemo, let tree = root else { return }
        let rule = finding.rule
        let open = appsToClose(for: rule)
        guard open.isEmpty else {
            notice = Notice(title: String(localized: "Quit \(open.formatted()) first"),
                            text: String(localized: "It’s using these files right now."))
            return
        }
        clearing = rule.id
        let nodes = finding.nodes
        Task {
            defer { clearing = nil }
            let (outcome, updated) = await Self.clear(nodes, rule: rule, tree: tree)
            do { try showChanged(updated) } catch { phase = .ready }
            report(outcome, freed: tree.bytes - updated.bytes, rule: rule)
        }
    }

    /// Clears, then measures what's left instead of assuming it all went.
    @concurrent
    private static func clear(_ nodes: [FileNode], rule: Rule, tree: FileNode) async -> (Cleaner.Outcome, FileNode) {
        let outcome = Cleaner().clear(nodes.map(\.path), for: rule)
        var updated = tree
        for node in nodes {
            let left = try? await DiskScanner(root: node.path, displayRoot: node.path).scan().root
            updated = updated.updating(node.path, with: left)
        }
        return (outcome, updated)
    }

    private func report(_ outcome: Cleaner.Outcome, freed: Int64, rule: Rule) {
        let size = max(0, freed).sizeText
        if !outcome.cleared.isEmpty { log(rule.title, bytes: max(0, freed), toBin: rule.action == .bin) }
        if let failure = outcome.failures.sorted(by: { $0.key < $1.key }).first {
            notice = Notice(title: String(localized: "Some of it is still there"),
                            text: String(localized: "\(size) cleared. \((failure.key as NSString).abbreviatingWithTildeInPath): \(failure.value)"))
        } else if rule.action == .bin {
            notice = Notice(title: String(localized: "Moved to the Bin"),
                            text: String(localized: "The space is freed when you empty the Bin. Until then you can put it back."))
        } else {
            notice = Notice(title: String(localized: "\(size) cleared"), text: rule.consequence)
        }
    }

    func reveal(_ path: String) {
        guard !isDemo else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    private func showDemo() {
        switch UserDefaults.standard.string(forKey: "LegroomPage") {
        case "welcome": return
        case "scanning":
            phase = .scanning
            scannedFiles = 128_364
            scannedBytes = 52_600_000_000
            return
        default: break
        }
        let demo = Demo.make(home: home)
        // The menu bar panel's other states.
        switch UserDefaults.standard.string(forKey: "LegroomMenu") {
        case "unscanned":
            usage = demo.usage
            records = [ScanRecord(date: .now.addingTimeInterval(-3 * 86_400), free: 0, sizes: [:])]
            return
        case "scanning":
            usage = demo.usage
            phase = .scanning
            scannedFiles = 128_364
            scannedBytes = 52_600_000_000
            return
        default: break
        }
        scannedAt = .now.addingTimeInterval(-7200)
        looseDownloads = 34
        root = demo.scan.root
        blocked = demo.scan.blocked
        usage = demo.usage
        breakdown = Breakdown(scan: demo.scan, usage: demo.usage, home: home)
        findings = Finding.all(in: demo.scan.root, home: home)
        Demo.fill(self)
        phase = .ready
    }
}
