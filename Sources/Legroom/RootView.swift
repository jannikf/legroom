import SwiftUI
import LegroomCore

enum Page: String, CaseIterable, Identifiable {
    case overview, clear, explore, settings
    /// Settings has its own button beside the tabs.
    static let tabs: [Page] = [.overview, .clear, .explore]
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .overview: "Overview"
        case .clear: "Clear out"
        case .explore: "Explore"
        case .settings: "Settings"
        }
    }
    var symbol: String {
        switch self {
        case .overview: "chart.pie.fill"
        case .clear: "sparkles"
        case .explore: "folder.fill"
        case .settings: "gearshape.fill"
        }
    }
}

struct RootView: View {
    @Bindable var model: AppModel
    @Binding var page: Page

    var body: some View {
        Group {
            // Settings can be opened before and during a scan. The tabs lead back to it.
            if model.phase == .ready || page == .settings {
                ResultsView(model: model, page: $page)
            } else if model.phase == .scanning {
                ScanningView(model: model)
            } else {
                WelcomeView(model: model)
            }
        }
        .onChange(of: model.phase) { _, phase in
            // A scan started from Settings should show its progress.
            if phase == .scanning, page == .settings { page = .overview }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.workspace)
        .alert(model.notice?.title ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } }),
               presenting: model.notice) { _ in Button("OK") {} } message: { Text($0.text) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshAccess()
        }
    }
}

/// Keep the introduction anchored as permission and progress controls change height.
private struct ScanPanel<Content: View>: View {
    let scene: CabinScene
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 18) {
            CabinBanner(scene: scene) {
                HStack {
                    Image(systemName: "airplane").font(.title2)
                    Text("Legroom").font(.title.bold())
                }
                Text(title)
                    .font(.system(size: 33, weight: .black, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(subtitle)
                .font(.title3.weight(.medium))
                .multilineTextAlignment(.center)
            content()
        }
        .frame(maxWidth: 740, minHeight: 380, alignment: .top)
        .padding(40)
    }
}

struct WelcomeView: View {
    let model: AppModel

    var body: some View {
        ScanPanel(scene: .cramped, title: "Your Mac deserves an exit row.",
                  subtitle: "See what’s filling your Mac and decide what can go. Your files stay on this Mac.") {
            if model.hasFullDiskAccess {
                Label("Full Disk Access is on", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                Button("Scan my Mac") { model.startScan() }
                    .buttonStyle(CabinButtonStyle()).controlSize(.extraLarge)
            } else {
                AccessExplanation()
                HStack(spacing: 12) {
                    Button("Scan without Full Disk Access") { model.startScan() }
                    Button("Open System Settings…") { model.openFullDiskAccessSettings() }
                        .buttonStyle(CabinButtonStyle())
                }
                .controlSize(.extraLarge)
            }
        }
    }
}

private struct AccessExplanation: View {
    var body: some View {
        HStack(spacing: 14) {
            CabinIcon(symbol: "lock.open.fill", color: Theme.mint)
            VStack(alignment: .leading, spacing: 5) {
                Text("Full Disk Access is optional").font(.headline)
                Text("Allow access to include Photos, Messages, Mail and device backups. Without it, macOS may ask about individual folders during the scan.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }
}

struct ScanningView: View {
    let model: AppModel

    var body: some View {
        ScanPanel(scene: .luggage, title: "Checking the overhead bins…",
                  subtitle: "Measuring your disk. Nothing is being cleared.") {
            ProgressView().progressViewStyle(.linear).frame(width: 260)
            Text("\(model.scannedFiles, format: .number) files, \(model.scannedBytes.sizeText)")
                .foregroundStyle(.secondary).monospacedDigit()
            Button("Cancel") { model.cancelScan() }.keyboardShortcut(.cancelAction)
        }
    }
}

enum ResultsLayout {
    static let inset: CGFloat = 24
    static let gap: CGFloat = 16
    static let bannerHeight: CGFloat = 144
}

struct ResultsScrollView<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, ResultsLayout.inset)
                .padding(.bottom, ResultsLayout.inset)
        }
    }
}

struct ResultsView: View {
    let model: AppModel
    @Binding var page: Page
    @State private var chosen: String?

    var body: some View {
        let folder = model.root?.node(at: chosen ?? model.home) ?? model.root
        VStack(spacing: ResultsLayout.gap) {
            ResultsNavigation(model: model, page: $page)
                .layoutMarker(.navigation)
                .padding(.horizontal, ResultsLayout.inset)
                .padding(.top, 4)
            ResultsBanner(page: page, usage: model.usage, folder: folder)
                .padding(.horizontal, ResultsLayout.inset)

            // Retain scroll positions, disclosure state and the current folder across tabs.
            ZStack(alignment: .top) {
                OverviewView(model: model) { page = .clear }
                    .resultPage(.overview, selection: page)
                ClearView(model: model)
                    .resultPage(.clear, selection: page)
                if let folder {
                    ExploreView(folder: folder, open: { chosen = $0 }, reveal: model.reveal)
                        .resultPage(.explore, selection: page)
                }
                SettingsView()
                    .resultPage(.settings, selection: page)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .animation(nil, value: page)
    }
}

private extension View {
    func resultPage(_ page: Page, selection: Page) -> some View {
        let active = page == selection
        return layoutMarker(.content(page), active: active)
            .opacity(active ? 1 : 0)
            .allowsHitTesting(active)
            .disabled(!active)
            .accessibilityHidden(!active)
    }
}

private struct ResultsBanner: View {
    let page: Page
    let usage: VolumeUsage?
    let folder: FileNode?

    private var roomy: Bool {
        guard let usage else { return false }
        return usage.free >= usage.total / 5
    }

    private var scene: CabinScene {
        switch page {
        case .overview: roomy ? .roomy : .cramped
        case .clear: .luggage
        case .explore: .folders
        case .settings: .settings
        }
    }

    private var title: LocalizedStringKey {
        switch page {
        case .overview:
            guard let usage else { return "Mac storage" }
            return "\(usage.free.sizeText) free"
        case .clear: return "Lighten the load"
        case .explore: return "Who packed this?"
        case .settings: return "Adjust your seat"
        }
    }

    var body: some View {
        CabinBanner(scene: scene, height: ResultsLayout.bannerHeight) {
            Text(title)
                .font(.system(size: 34, weight: .black, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .layoutMarker(.title)
            Group {
                switch page {
                case .overview:
                    Text(roomy ? "An exit row for your files." : "Someone’s reclined into your knees.")
                case .clear:
                    Text("Even your caches packed for two weeks.")
                case .explore:
                    if let folder {
                        HStack(spacing: 6) {
                            Text(folder.name).truncationMode(.middle)
                            Text("• \(folder.bytes.sizeText)").fixedSize()
                        }
                    }
                case .settings:
                    Text("As far as it goes, anyway.")
                }
            }
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .layoutMarker(.subtitle)
        }
    }
}

private struct ResultsNavigation: View {
    let model: AppModel
    @Binding var page: Page

    var body: some View {
        HStack(spacing: 8) {
            LegroomBadge(size: 36)
            Text("Legroom").font(.system(size: 23, weight: .black, design: .rounded))
            Spacer()
            HStack(spacing: 3) {
                ForEach(Page.tabs) { destination in
                    let selected = page == destination
                    Button { page = destination } label: {
                        Label(destination.title, systemImage: destination.symbol)
                            .font(.headline)
                            .padding(.horizontal, 14).frame(height: 34)
                            .foregroundStyle(selected ? Theme.cream : Color.primary)
                            .background(selected ? Theme.pine : Color.clear, in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .background(Theme.surface, in: .capsule)
            .overlay { Capsule().strokeBorder(Theme.border) }
            Spacer()
            Button(model.root == nil ? "Scan my Mac" : "Scan Again", systemImage: "arrow.clockwise") { model.startScan() }
                .disabled(model.clearing != nil || model.phase == .scanning)
                .controlSize(.large)
                .help("Measure the disk")
            Button { page = .settings } label: {
                Label(Page.settings.title, systemImage: Page.settings.symbol)
                    .labelStyle(.iconOnly)
                    .font(.headline)
                    .frame(width: 34, height: 34)
                    .foregroundStyle(page == .settings ? Theme.cream : Color.primary)
                    .background(page == .settings ? Theme.pine : Color.clear, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityAddTraits(page == .settings ? .isSelected : [])
        }
    }
}
