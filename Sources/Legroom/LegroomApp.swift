import ServiceManagement
import SwiftUI

@main
struct LegroomApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()
    @AppStorage(SettingsKey.menuBar) private var menuBar = false

    init() { UserDefaults.standard.register(defaults: [SettingsKey.autoUpdate: true, SettingsKey.warnBelowGB: 20]) }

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

        MenuBarExtra(isInserted: $menuBar) {
            MenuBarContent(model: model)
        } label: {
            Image(systemName: model.isLowOnSpace ? "exclamationmark.triangle.fill" : "internaldrive")
                .accessibilityLabel("Legroom")
        }

        Settings { SettingsView().tint(Theme.accent) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Updater.shared.start()
        Demo.snapshotIfAsked()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !UserDefaults.standard.bool(forKey: SettingsKey.menuBar)
    }
}

struct LegroomBadge: View {
    let size: CGFloat
    var body: some View { Image(nsImage: LegroomLogo.badge(size: size)).accessibilityHidden(true) }
}

private struct SettingsView: View {
    @AppStorage(SettingsKey.autoUpdate) private var autoUpdate = true
    @AppStorage(SettingsKey.menuBar) private var menuBar = false
    @AppStorage(SettingsKey.warnBelowGB) private var warnBelow = 20
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Toggle("Show in the menu bar", isOn: $menuBar)
                    .onChange(of: menuBar) { _, on in if on { SpaceWarning.askPermission() } }
                Picker("Warn when free space drops below", selection: $warnBelow) {
                    ForEach([10, 20, 50, 100], id: \.self) { Text("\($0) GB").tag($0) }
                }
                .disabled(!menuBar)
                Toggle("Open Legroom at login", isOn: $opensAtLogin)
                    .disabled(!menuBar)
                    .onChange(of: opensAtLogin) { _, on in
                        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() } catch {}
                        opensAtLogin = SMAppService.mainApp.status == .enabled
                    }
            }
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
