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
    let usage: VolumeUsage?
    @AppStorage(SettingsKey.menuBarShowsSpace) private var showsSpace = false
    @AppStorage(SettingsKey.warnBelowGB) private var warnBelow = 20

    var body: some View {
        let passenger = PassengerStatus(usage: usage, warnBelowGB: warnBelow)
        HStack(spacing: 4) {
            Image(nsImage: passenger.icon)
            if showsSpace, let usage { Text(usage.available.sizeText).monospacedDigit() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Legroom — \(passenger.title)")
    }
}

struct MenuBarPanel: View {
    let model: AppModel
    @State var showsSettings = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dialog = Updater.shared.panelDialog
        let isCovered = showsSettings || dialog != nil
        // macOS doesn't shrink the open panel, so anything shorter would float in the middle of it.
        // The overview always sets the size, and the other pages are laid over it.
        VStack(spacing: 12) {
            overview
            MenuFooter { showsSettings = true }
        }
        .opacity(isCovered ? 0 : 1)
        .offset(x: showsSettings && !reduceMotion ? -40 : 0)
        .disabled(isCovered)
        .accessibilityHidden(isCovered)
        .overlay(alignment: .top) {
            if let dialog {
                MenuUpdate(dialog: dialog)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94)))
            } else if showsSettings {
                MenuSettings(back: { showsSettings = false }, openPage: { open(.settings) })
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: 40)))
            }
        }
        .animation(.snappy(duration: 0.28), value: showsSettings)
        .animation(.snappy(duration: 0.28), value: dialog != nil)
        .padding(12)
        .frame(width: 380)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.workspace)
        .tint(Theme.accent)
        .task { await model.refreshMenuBar() }
        .onDisappear {
            // Nobody's watching, and the next opening should start on the overview.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                showsSettings = false
                Updater.shared.panelClosed()
            }
        }
    }

    @ViewBuilder private var overview: some View {
        let status = MenuBarStatus(model)
        MenuTicket(usage: status.usage, isLow: status.isLow)
        MenuScan(stage: status.stage, scan: scan, cancel: model.cancelScan)
            .padding(.horizontal, 4)
        VStack(spacing: 0) {
            MenuRow(title: "Tidy Downloads", symbol: "wand.and.stars", color: Theme.mint,
                    detail: status.looseDownloads.map { $0 == 1 ? String(localized: "1 loose file") : String(localized: "\($0) loose files") }) {
                model.tidyDownloads()
                open(.tidy)
            }
            Divider().padding(.leading, 58)
            MenuRow(title: "Open Legroom", symbol: "macwindow", color: Theme.lavender) { open(nil) }
            if status.clearable > 0 {
                Divider().padding(.leading, 58)
                MenuRow(title: "Clear out", symbol: "sparkles", color: Theme.peach,
                        detail: status.clearable.sizeText) { open(.clear) }
            }
        }
        .menuCard()
        if !status.grown.isEmpty {
            MenuGrowth(grown: status.grown, shorten: model.shorten) { open(.overview) }
        }
    }

    /// The first scan without Full Disk Access makes macOS ask about folders, so the welcome page explains that first.
    private func scan() {
        if model.root == nil, !model.hasFullDiskAccess { open(.overview) } else { model.startScan() }
    }

    private func open(_ page: Page?) {
        if let page { model.page = page }
        openWindow(id: "main")
        NSApp.activate()
    }
}

private extension View {
    func menuCard() -> some View {
        background(Theme.surface)
            .clipShape(.rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border).allowsHitTesting(false) }
    }
}

private struct MenuTicket: View {
    let usage: VolumeUsage?
    let isLow: Bool

    private var passenger: PassengerStatus {
        guard let usage else { return .unknown }
        let status = PassengerStatus(available: usage.available, total: usage.total)
        return isLow && status != .unknown ? .low : status
    }

    var body: some View {
        let scene: CabinScene = passenger == .high ? .roomy : .cramped
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Legroom", systemImage: "airplane")
                        .font(.system(size: 14, weight: .black, design: .rounded))
                    if let usage, passenger != .unknown {
                        Text("\(usage.available.sizeText) available")
                            .font(.system(size: 25, weight: .black, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        if passenger == .low {
                            Label("Space is running low", systemImage: "exclamationmark.triangle.fill")
                                .font(.callout.bold())
                        } else {
                            Text(passenger == .high ? "Full recline. Zero knee drama." : "Your knees have met your chin.")
                                .font(.callout.weight(.medium))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Text("Storage unavailable").font(.title3.bold())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                CabinArt(scene: scene, compact: true)
                    .frame(width: 121, height: 93)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Theme.ink)
            .padding(.leading, 16)
            .padding(.trailing, 5)
            .frame(minHeight: 108)
            .background(passenger == .low ? Theme.peach : scene.backdrop)
            if let usage, passenger != .unknown {
                MenuCapacity(usage: usage)
                    .overlay(alignment: .top) { TicketSeam() }
            }
        }
        .menuCard()
    }
}

private struct TicketSeam: View {
    var body: some View {
        Canvas { context, size in
            let radius = size.height / 2
            var seam = Path()
            seam.move(to: CGPoint(x: 0, y: radius))
            seam.addLine(to: CGPoint(x: size.width, y: radius))
            context.stroke(seam, with: .color(Theme.ink.opacity(0.35)),
                           style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            for x in [CGFloat.zero, size.width] {
                let notch = CGRect(x: x - radius, y: 0, width: size.height, height: size.height)
                context.fill(Path(ellipseIn: notch), with: .color(Theme.workspace))
            }
        }
        .frame(height: 14)
        .offset(y: -7)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct MenuCapacity: View {
    let usage: VolumeUsage

    var body: some View {
        let total = max(1, usage.total)
        let free = min(total, max(0, usage.free))
        let purgeable = min(total - free, max(0, usage.purgeable))
        let used = total - free - purgeable
        VStack(spacing: 10) {
            GeometryReader { geometry in
                let scale = geometry.size.width / CGFloat(total)
                HStack(spacing: 0) {
                    Theme.accent.frame(width: CGFloat(used) * scale)
                    Theme.marigold.frame(width: CGFloat(purgeable) * scale)
                    Theme.sky.frame(width: CGFloat(free) * scale)
                }
            }
            .frame(height: 10)
            .clipShape(.capsule)
            .accessibilityHidden(true)
            HStack(spacing: 4) {
                item("Used", used, Theme.accent)
                Spacer(minLength: 0)
                item("Cleared as needed", purgeable, Theme.marigold)
                Spacer(minLength: 0)
                item("Free now", free, Theme.sky)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(usage.total.sizeText) capacity")
    }

    private func item(_ label: LocalizedStringKey, _ bytes: Int64, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(label).font(.caption).foregroundStyle(.secondary)
            }
            Text(bytes.sizeText).font(.headline).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct MenuScan: View {
    let stage: MenuBarStatus.Stage
    let scan: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            switch stage {
            case .unscanned(let last):
                Label(last.map { String(localized: "Last scan \($0.agoText)") } ?? String(localized: "Not scanned yet"),
                      systemImage: "clock")
                Spacer()
                Button("Scan", action: scan)
            case .scanning(let files, let bytes):
                ProgressView().controlSize(.small)
                Text("\(files, format: .number) files, \(bytes.sizeText)").monospacedDigit()
                Spacer()
                Button("Cancel", action: cancel)
            case .scanned(let date):
                Label("Scanned \(date.agoText)", systemImage: "checkmark.circle.fill")
                Spacer()
                Button("Scan Again", systemImage: "arrow.clockwise", action: scan)
            }
        }
        .font(.callout.weight(.medium))
        .buttonStyle(CabinButtonStyle())
        .frame(minHeight: 36)
    }
}

private struct MenuGrowth: View {
    let grown: [Growth]
    let shorten: (String) -> String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("What grew?", systemImage: "chart.line.uptrend.xyaxis")
                        .font(.headline)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.callout.bold())
                }
                .foregroundStyle(Theme.accent)
                ForEach(grown) { item in
                    HStack {
                        Text(shorten(item.path)).lineLimit(1).truncationMode(.middle)
                            .help(item.path)
                        Spacer(minLength: 4)
                        Text(verbatim: "+" + item.change.sizeText).monospacedDigit().bold().fixedSize()
                    }
                    .font(.callout)
                }
            }
            .padding(13)
            .contentShape(.rect)
        }
        .buttonStyle(MenuHighlight())
        .menuCard()
        .accessibilityHint("Open Overview")
    }
}

private struct MenuRow: View {
    let title: LocalizedStringKey
    let symbol: String
    let color: Color
    var detail: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                CabinIcon(symbol: symbol, color: color)
                Text(title).font(.headline)
                Spacer(minLength: 0)
                if let detail { Text(detail).foregroundStyle(.secondary).monospacedDigit() }
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(MenuHighlight())
    }
}

private struct MenuHighlight: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Theme.accent.opacity(configuration.isPressed ? 0.18 : hovered ? 0.09 : 0))
            .animation(.easeOut(duration: 0.12), value: hovered)
            .onHover { hovered = $0 }
    }
}

private struct MenuFooter: View {
    let settings: () -> Void

    var body: some View {
        HStack {
            Button("Settings…", systemImage: "gearshape", action: settings)
            Spacer()
            MenuUpdateButton()
            Spacer()
            Button("Quit", systemImage: "power") { NSApp.terminate(nil) }
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .padding(.horizontal, 5)
        .frame(minHeight: 24)
    }
}

/// Checks without leaving the panel. `MenuUpdate` shows what comes of it.
private struct MenuUpdateButton: View {
    var body: some View {
        let updater = Updater.shared
        if updater.isBusy, updater.panelDialog == nil {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Checking…").foregroundStyle(.secondary)
            }
        } else {
            Button("Check for Updates…") { updater.check(userInitiated: true, inPanel: true) }
                .disabled(updater.panelDialog?.progress != nil)
        }
    }
}

/// Fills the panel: a short message in the middle, or a new version with its release notes.
private struct MenuUpdate: View {
    let dialog: UpdateDialog

    var body: some View {
        VStack(spacing: 14) {
            if dialog.notes == nil { Spacer(minLength: 0) }
            LegroomBadge(size: 56)
            VStack(spacing: 6) {
                Text(dialog.title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if let progress = dialog.progress {
                    UpdateProgressView(progress: progress).padding(.top, 6)
                } else {
                    Text(dialog.text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.center)
            if let notes = dialog.notes {
                VStack(alignment: .leading, spacing: 8) {
                    Text("What’s new").font(.headline)
                    ScrollView {
                        Text(notes)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(14)
                .background(Theme.workspace, in: .rect(cornerRadius: 10))
            }
            HStack {
                ForEach(dialog.choices) { choice in
                    UpdateChoiceButton(choice: choice, disabled: dialog.progress.map { $0.phase != .downloading } ?? false) {
                        dialog.choose(choice.response)
                    }
                }
            }
            .controlSize(.large)
            if dialog.notes == nil { Spacer(minLength: 0) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .menuCard()
    }
}

/// "Show in the menu bar" is only on the Settings page: turning it off here would close the
/// panel, and could leave Legroom running with nothing to click.
private struct MenuSettings: View {
    let back: () -> Void
    let openPage: () -> Void
    @AppStorage(SettingsKey.autoUpdate) private var autoUpdate = true

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Text("Settings").font(.headline).accessibilityAddTraits(.isHeader)
                HStack {
                    Button("Back", systemImage: "chevron.backward", action: back)
                    Spacer()
                }
            }
            .padding(.horizontal, 5)
            VStack(alignment: .leading, spacing: 12) { MenuBarOptions() }
                .padding(14)
                .menuCard()
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $autoUpdate) {
                    Text("Check for updates every day").frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Text("Version \(Updater.shared.currentVersion)")
                    Spacer()
                    MenuUpdateButton()
                }
            }
            .padding(14)
            .menuCard()
            HStack {
                Button("All settings in Legroom", systemImage: "macwindow", action: openPage)
                Spacer()
            }
            .font(.callout)
            .padding(.horizontal, 5)
        }
        .toggleStyle(.switch)
        .buttonStyle(.borderless)
    }
}
