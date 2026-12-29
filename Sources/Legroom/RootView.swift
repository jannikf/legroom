import SwiftUI
import LegroomCore

enum Page: String, CaseIterable, Identifiable {
    case overview, clear, tidy, explore, large, duplicates, similar, apps, developer, history, settings
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .overview: "Overview"
        case .clear: "Clear out"
        case .tidy: "Tidy up"
        case .explore: "Explore"
        case .large: "Large and old"
        case .duplicates: "Duplicates"
        case .similar: "Similar photos"
        case .apps: "Apps"
        case .developer: "Developer"
        case .history: "History"
        case .settings: "Settings"
        }
    }

    /// The headline on the banner.
    var headline: LocalizedStringKey {
        switch self {
        case .overview: "Mac storage"
        case .clear: "Lighten the load"
        case .tidy: "Everything in its seat"
        case .explore: "Who packed this?"
        case .large: "Excess baggage"
        case .duplicates: "Packed it twice"
        case .similar: "One more, just in case"
        case .apps: "Frequent flyers"
        case .developer: "Crew only"
        case .history: "Left at the gate"
        case .settings: "Adjust your seat"
        }
    }

    var caption: LocalizedStringKey {
        switch self {
        case .overview, .explore: ""
        case .clear: "Even your caches packed for two weeks."
        case .tidy: "Your Downloads folder has never checked a bag."
        case .large: "Large files, and the ones nobody claimed."
        case .duplicates: "Same file, second suitcase."
        case .similar: "Eleven photos of the same wing."
        case .apps: "And what the others left in the seat pocket."
        case .developer: "Simulators, dependencies and Docker."
        case .history: "What you’ve cleared so far."
        case .settings: "As far as it goes, anyway."
        }
    }

    var scene: CabinScene {
        switch self {
        case .overview: .cramped
        case .settings: .settings
        case .tidy, .explore, .similar, .history: .folders
        case .clear, .large, .duplicates, .apps, .developer: .luggage
        }
    }
}

/// What the bar at the top shows. Some sections have several pages.
enum PageSection: CaseIterable, Identifiable {
    case overview, clear, tidy, explore, files, more
    var id: Self { self }

    var pages: [Page] {
        switch self {
        case .overview: [.overview]
        case .clear: [.clear]
        case .tidy: [.tidy]
        case .explore: [.explore]
        case .files: [.large, .duplicates, .similar]
        case .more: [.apps, .developer, .history]
        }
    }
    var title: LocalizedStringKey {
        switch self {
        case .files: "Files"
        case .more: "More"
        default: pages[0].title
        }
    }
    var symbol: String {
        switch self {
        case .overview: "chart.pie.fill"
        case .clear: "sparkles"
        case .tidy: "wand.and.stars"
        case .explore: "folder.fill"
        case .files: "doc.on.doc.fill"
        case .more: "ellipsis.circle.fill"
        }
    }

    init(of page: Page) { self = Self.allCases.first { $0.pages.contains(page) } ?? .overview }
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
        .onAppear { model.refreshIfOld() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshAccess()
            model.refreshIfOld()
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
                    ExploreView(model: model, folder: folder, open: { chosen = $0 })
                        .resultPage(.explore, selection: page)
                }
                // These work out their contents when they're opened, and the model keeps the results.
                if ![.overview, .clear, .explore].contains(page) {
                    SectionPage(model: model, page: $page).resultPage(page, selection: page)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !model.collected.isEmpty { CollectorBar(model: model) }
            }
        }
        .animation(nil, value: page)
    }
}

private struct SectionPage: View {
    let model: AppModel
    @Binding var page: Page

    var body: some View {
        let pages = PageSection(of: page).pages
        VStack(alignment: .leading, spacing: 12) {
            if pages.count > 1 {
                Picker("Page", selection: $page) { ForEach(pages) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .padding(.horizontal, ResultsLayout.inset)
            }
            Group {
                switch page {
                case .settings: SettingsView()
                case .tidy: TidyView(model: model)
                case .large: LargeFilesView(model: model)
                case .duplicates: DuplicatesView(model: model)
                case .similar: SimilarPhotosView(model: model)
                case .apps: AppsView(model: model)
                case .developer: DeveloperView(model: model)
                case .history: HistoryView(items: model.cleared)
                case .overview, .clear, .explore: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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
        return usage.available >= usage.total / 5
    }

    private var title: LocalizedStringKey {
        guard page == .overview, let usage else { return page.headline }
        return "\(usage.available.sizeText) available"
    }

    var body: some View {
        CabinBanner(scene: page == .overview && roomy ? .roomy : page.scene, height: ResultsLayout.bannerHeight) {
            Text(title)
                .font(.system(size: 34, weight: .black, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .layoutMarker(.title)
            Group {
                switch page {
                case .overview:
                    Text(roomy ? "An exit row for your files." : "Someone’s reclined into your knees.")
                case .explore:
                    if let folder {
                        HStack(spacing: 6) {
                            Text(folder.name).truncationMode(.middle)
                            Text("• \(folder.bytes.sizeText)").fixedSize()
                        }
                    }
                default:
                    Text(page.caption)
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
        // Keep every tab the same width when the selection changes.
        ViewThatFits(in: .horizontal) {
            bar(compact: false)
            bar(compact: true)
        }
    }

    private func bar(compact: Bool) -> some View {
        HStack(spacing: 8) {
            LegroomBadge(size: 36)
            Text("Legroom").font(.system(size: 23, weight: .black, design: .rounded)).fixedSize()
            Spacer(minLength: 8)
            HStack(spacing: 3) {
                ForEach(PageSection.allCases) { section in
                    SectionTab(section: section, selected: page != .settings && PageSection(of: page) == section, compact: compact) {
                        if page == .settings || PageSection(of: page) != section { page = section.pages[0] }
                    }
                }
            }
            .padding(4)
            .background(Theme.surface, in: .capsule)
            .overlay { Capsule().strokeBorder(Theme.border) }
            Spacer(minLength: 8)
            if model.isRefreshing {
                ProgressView().controlSize(.small).help("Measuring again in the background").accessibilityLabel("Measuring again in the background")
            }
            Button(model.root == nil ? "Scan my Mac" : "Scan Again", systemImage: "arrow.clockwise") { model.startScan() }
                .fixedSize()
                .disabled(model.clearing != nil || model.isMoving || model.phase == .scanning)
                .controlSize(.large)
                .help(model.root == nil ? "Measure the disk" : "Last scanned \(model.scannedAt.formatted(.relative(presentation: .named)))")
            Button { page = .settings } label: {
                Label(Page.settings.title, systemImage: "gearshape.fill")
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
        .frame(height: 44)
    }
}

private struct SectionTab: View {
    let section: PageSection
    let selected: Bool
    let compact: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: section.symbol)
                if !compact { Text(section.title).fixedSize() }
            }
            .font(.headline)
            .padding(.horizontal, 12).frame(height: 34)
            .foregroundStyle(selected ? Theme.cream : Color.primary)
            .background(selected ? Theme.pine : Color.clear, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .help(Text(section.title))
        .accessibilityLabel(Text(section.title))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
