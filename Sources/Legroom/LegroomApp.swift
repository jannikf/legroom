import SwiftUI

@main
struct LegroomApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()

    init() { UserDefaults.standard.register(defaults: [SettingsKey.autoUpdate: true]) }

    var body: some Scene {
        Window("Legroom", id: "main") {
            RootView(model: model)
                .frame(minWidth: 820, minHeight: 560)
                .tint(Theme.accent)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 980, height: 700)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Updater.shared.check(userInitiated: true) }
            }
            CommandGroup(after: .newItem) {
                Button("Scan Again") { model.startScan() }
                    .keyboardShortcut("r")
                    .disabled(model.phase == .scanning)
            }
        }

        Settings { SettingsView().tint(Theme.accent) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Updater.shared.start()
        Demo.snapshotIfAsked()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct LegroomBadge: View {
    let size: CGFloat
    var body: some View { Image(nsImage: LegroomLogo.badge(size: size)).accessibilityHidden(true) }
}

private struct SettingsView: View {
    @AppStorage(SettingsKey.autoUpdate) private var autoUpdate = true

    var body: some View {
        Form {
            Toggle("Check for updates every day", isOn: $autoUpdate)
            LabeledContent("Version \(Updater.shared.currentVersion)") {
                Button("Check for Updates…") { Updater.shared.check(userInitiated: true) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}
