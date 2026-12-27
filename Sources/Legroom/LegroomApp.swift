import SwiftUI

@main
struct LegroomApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()
    @AppStorage(SettingsKey.menuBar) private var menuBar = true

    init() {
        UserDefaults.standard.register(defaults: [SettingsKey.autoUpdate: true, SettingsKey.warnBelowGB: 20, SettingsKey.menuBar: true])
    }

    var body: some Scene {
        @Bindable var model = model
        Window("Legroom", id: "main") {
            RootView(model: model, page: $model.page)
                .frame(minWidth: 820, minHeight: 560)
                .tint(Theme.accent)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 980, height: 700)
        .commands {
            SettingsCommands(page: $model.page)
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
            MenuBarPanel(model: model)
        } label: {
            MenuBarLabel(usage: model.usage)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Settings is a page in the main window, so the menu item and ⌘, go there.
private struct SettingsCommands: Commands {
    @Binding var page: Page
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                page = .settings
                openWindow(id: "main")
            }
            .keyboardShortcut(",")
        }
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
