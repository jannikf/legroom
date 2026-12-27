import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case overview, clear, explore
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .overview: "Overview"
        case .clear: "Clear out"
        case .explore: "Explore"
        }
    }
    var symbol: String {
        switch self {
        case .overview: "chart.bar.xaxis"
        case .clear: "sparkles.rectangle.stack"
        case .explore: "folder"
        }
    }
}

struct RootView: View {
    @Bindable var model: AppModel
    @State private var page = Page(rawValue: UserDefaults.standard.string(forKey: "LegroomPage") ?? "") ?? .overview

    var body: some View {
        Group {
            switch model.phase {
            case .welcome: WelcomeView(model: model)
            case .scanning: ScanningView(model: model)
            case .ready: ResultsView(model: model, page: $page)
            }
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

private struct WelcomeView: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            LegroomBadge(size: 96)
            Text("See what’s filling your Mac").font(.largeTitle.bold())
            Text("Legroom measures your disk, explains what it finds in plain words, and helps you clear what you don’t need. Nothing leaves your Mac.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if model.hasFullDiskAccess {
                Label("Full Disk Access is on", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                Button("Scan my Mac") { model.startScan() }
                    .buttonStyle(.borderedProminent).controlSize(.extraLarge)
            } else {
                AccessExplanation()
                HStack(spacing: 12) {
                    Button("Scan without it") { model.startScan() }
                    Button("Open System Settings…") { model.openFullDiskAccessSettings() }
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.extraLarge)
            }
        }
        .frame(maxWidth: 500)
        .padding(40)
    }
}

private struct AccessExplanation: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Turn on Full Disk Access first", systemImage: "lock.open").font(.headline)
            Text("Otherwise macOS hides Photos, Messages, Mail and device backups, which are often the largest things on a Mac. It will also ask you about folders one at a time.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }
}

private struct ScanningView: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            LegroomBadge(size: 72)
            Text("Measuring your disk…").font(.title2.bold())
            ProgressView().progressViewStyle(.linear).frame(width: 260)
            Text("\(model.scannedFiles, format: .number) files, \(model.scannedBytes.sizeText)")
                .foregroundStyle(.secondary).monospacedDigit()
            Button("Cancel") { model.cancelScan() }.keyboardShortcut(.cancelAction)
        }
    }
}

private struct ResultsView: View {
    let model: AppModel
    @Binding var page: Page

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: Binding(get: { page }, set: { if let new = $0 { page = new } })) { page in
                Label(page.title, systemImage: page.symbol).tag(page)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            Group {
                switch page {
                case .overview: OverviewView(model: model) { page = .clear }
                case .clear: ClearView(model: model)
                case .explore: ExploreView(model: model)
                }
            }
            .background(Theme.workspace)
            .navigationTitle(page.title)
            .toolbar {
                Button("Scan Again", systemImage: "arrow.clockwise") { model.startScan() }
                    .disabled(model.clearing != nil)
                    .help("Measure the disk again")
            }
        }
    }
}
