import LegroomCore
import SwiftUI

/// Everything the menu bar shows, worked out in one place. The views below only draw it, so they
/// can be redesigned without touching how it works. See docs/menu-bar.md.
struct MenuBarStatus {
    enum Stage: Equatable {
        /// Not scanned since Legroom opened. The date is that of an earlier scan, if there is one.
        case unscanned(last: Date?)
        case scanning(files: Int, bytes: Int64)
        /// The date of this scan.
        case scanned(Date)
    }

    let stage: Stage
    let usage: VolumeUsage?
    let isLow: Bool
    /// What has grown most since the earlier scan, largest first.
    let grown: [Growth]
    /// What Clear out can delete that comes back by itself.
    let clearable: Int64
    /// Loose files in Downloads, or nil when Legroom hasn't been given a look.
    let looseDownloads: Int?

    @MainActor init(_ model: AppModel) {
        stage = switch model.phase {
        case .welcome: .unscanned(last: model.records.first?.date)
        case .scanning: .scanning(files: model.scannedFiles, bytes: model.scannedBytes)
        case .ready: .scanned(model.scannedAt)
        }
        usage = model.usage
        isLow = model.isLowOnSpace
        grown = Array(model.growth.filter { $0.change > 0 }.prefix(3))
        clearable = model.findings.filter { $0.rule.action == .delete }.reduce(0) { $0 + $1.bytes }
        looseDownloads = model.looseDownloads
    }
}

extension AppModel {
    /// Called each time the panel opens.
    func refreshMenuBar() async {
        guard !isDemo else { return }
        refreshAccess()
        if let current = try? await Task.detached(operation: { try VolumeUsage.current() }).value { setUsage(current) }
        // Looking in Downloads makes macOS ask for permission. Opening a menu shouldn't.
        guard hasFullDiskAccess || root != nil else { return }
        let home = home
        looseDownloads = await Task.detached { try? Tidier(folder: home + "/Downloads", home: home).looseFiles().count }.value
    }

    /// Suggestions for Downloads, unless there already are some to look at.
    func tidyDownloads() {
        page = .tidy
        if case .choosing = tidy { suggestTidying(home + "/Downloads") }
        // The page comes up once there's a scan. Without Full Disk Access the welcome page explains first.
        if phase == .welcome, hasFullDiskAccess { startScan() }
    }
}

// MARK: - Appearance

/// The icon itself. macOS draws it in one colour, so its states have to differ in shape.
struct MenuBarLabel: View {
    let status: MenuBarStatus
    @AppStorage(SettingsKey.menuBarShowsSpace) private var showsSpace = false

    /// Nil for the passenger, who stands for all being well.
    private var symbol: String? {
        if case .scanning = status.stage { return "arrow.triangle.2.circlepath" }
        return status.isLow ? "exclamationmark.triangle.fill" : nil
    }

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) } else { Image(nsImage: LegroomLogo.menuBar) }
            if showsSpace, let usage = status.usage { Text(usage.available.sizeText).monospacedDigit() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status.isLow ? "Legroom, space is running low" : "Legroom")
    }
}

struct MenuBarPanel: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let status = MenuBarStatus(model)
        VStack(alignment: .leading, spacing: 14) {
            if let usage = status.usage { MenuSpace(usage: usage, isLow: status.isLow) }
            Divider()
            MenuScan(stage: status.stage, scan: scan, cancel: model.cancelScan)
            if !status.grown.isEmpty { MenuGrowth(grown: status.grown, shorten: model.shorten) { open(.overview) } }
            Divider()
            VStack(spacing: 2) {
                if status.clearable > 0 {
                    MenuRow(title: "Clear out", symbol: "sparkles", detail: status.clearable.sizeText) { open(.clear) }
                }
                MenuRow(title: "Tidy Downloads", symbol: "wand.and.stars",
                        detail: status.looseDownloads.map { $0 == 1 ? String(localized: "1 loose file") : String(localized: "\($0) loose files") }) {
                    model.tidyDownloads()
                    open(.tidy)
                }
                MenuRow(title: "Open Legroom", symbol: "macwindow") { open(nil) }
            }
            Divider()
            MenuFooter()
        }
        .padding(16)
        .frame(width: 320)
        .task { await model.refreshMenuBar() }
    }

    /// The first scan without Full Disk Access makes macOS ask about folders, so the welcome page explains that first.
    private func scan() {
        if model.root == nil, !model.hasFullDiskAccess { open(nil) } else { model.startScan() }
    }

    private func open(_ page: Page?) {
        if let page { model.page = page }
        openWindow(id: "main")
        NSApp.activate()
    }
}

private struct MenuSpace: View {
    let usage: VolumeUsage
    let isLow: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(usage.available.sizeText) available").font(.title2.bold()).monospacedDigit()
            GeometryReader { geometry in
                let width = geometry.size.width, total = CGFloat(max(1, usage.total))
                HStack(spacing: 0) {
                    (isLow ? Color.orange : Theme.accent).frame(width: width * CGFloat(usage.total - usage.available) / total)
                    Theme.accent.opacity(0.35).frame(width: width * CGFloat(usage.purgeable) / total)
                    Theme.track
                }
            }
            .frame(height: 8)
            .clipShape(.capsule)
            .accessibilityHidden(true)
            Text(usage.purgeable > 100_000_000
                 ? "\(usage.free.sizeText) free now, \(usage.purgeable.sizeText) cleared when needed"
                 : "of \(usage.total.sizeText)")
                .font(.callout).foregroundStyle(.secondary)
            if isLow { Label("Space is running low", systemImage: "exclamationmark.triangle.fill").font(.callout.bold()) }
        }
    }
}

private struct MenuScan: View {
    let stage: MenuBarStatus.Stage
    let scan: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack {
            switch stage {
            case .unscanned(let last):
                Text(last.map { String(localized: "Last scan \($0.agoText)") } ?? String(localized: "Not scanned yet"))
                Spacer()
                Button("Scan", action: scan)
            case .scanning(let files, let bytes):
                ProgressView().controlSize(.small)
                Text("\(files, format: .number) files, \(bytes.sizeText)").monospacedDigit()
                Spacer()
                Button("Cancel", action: cancel)
            case .scanned(let date):
                Text("Scanned \(date.agoText)")
                Spacer()
                Button("Scan Again", action: scan)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}

private struct MenuGrowth: View {
    let grown: [Growth]
    let shorten: (String) -> String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                Text("What grew?").font(.headline)
                ForEach(grown) { item in
                    HStack {
                        Text(shorten(item.path)).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(verbatim: "+" + item.change.sizeText).monospacedDigit()
                    }
                    .font(.callout)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct MenuRow: View {
    let title: LocalizedStringKey
    let symbol: String
    var detail: String?
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 20)
                Text(title)
                Spacer()
                if let detail { Text(detail).foregroundStyle(.secondary).monospacedDigit() }
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(isHovered ? Color.primary.opacity(0.08) : .clear, in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .padding(.horizontal, -8)
    }
}

private struct MenuFooter: View {
    var body: some View {
        HStack {
            SettingsLink { Text("Settings…") }
            Button("Check for Updates…") { Updater.shared.check(userInitiated: true) }
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
        }
        .buttonStyle(.borderless)
        .font(.callout)
    }
}
