import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @AppStorage(SettingsKey.autoUpdate) private var autoUpdate = true
    @AppStorage(SettingsKey.menuBar) private var menuBar = true

    var body: some View {
        ResultsScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Menu bar").font(.title2.bold())
                Toggle(isOn: $menuBar) {
                    Text("Show in the menu bar").frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("Legroom stays open when you close the window and checks available space every minute. Without the menu bar icon, it’s in the Dock instead.")
                    .foregroundStyle(.secondary)
                HStack(spacing: 24) {
                    StatusKey(status: .high, caption: "20% or more available")
                    StatusKey(status: .medium, caption: "10% to under 20% available")
                    StatusKey(status: .low, caption: "Under 10% or below warning limit")
                }
                Divider()
                MenuBarOptions().disabled(!menuBar)
            }
            .toggleStyle(.switch)
            .card()
            VStack(alignment: .leading, spacing: 14) {
                Text("Updates").font(.title2.bold())
                Toggle(isOn: $autoUpdate) {
                    Text("Check for updates every day").frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                Divider()
                HStack {
                    Text("Version \(Updater.shared.currentVersion)")
                    Spacer()
                    Button("Check for Updates…") { Updater.shared.check(userInitiated: true) }
                }
            }
            .card()
        }
    }
}

/// The menu bar's own settings, on the Settings page and in the panel.
struct MenuBarOptions: View {
    @AppStorage(SettingsKey.menuBarShowsSpace) private var showsSpace = false
    @AppStorage(SettingsKey.warnBelowGB) private var warnBelow = 20
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Group {
            Toggle(isOn: $showsSpace) {
                Text("Show available space beside the icon").frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text("Warn when available space drops below")
                Spacer()
                Picker("Warning limit", selection: $warnBelow) {
                    ForEach([10, 20, 50, 100], id: \.self) { Text("\($0) GB").tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            Toggle(isOn: $opensAtLogin) {
                Text("Open Legroom at login").frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: opensAtLogin) { _, on in
                guard on != (SMAppService.mainApp.status == .enabled) else { return }
                do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() } catch {}
                opensAtLogin = SMAppService.mainApp.status == .enabled
            }
        }
    }
}

private struct StatusKey: View {
    let status: PassengerStatus
    let caption: LocalizedStringKey

    var body: some View {
        HStack {
            Image(nsImage: status.icon).accessibilityLabel(status.title)
            Text(caption)
        }
    }
}
