import ServiceManagement
import SwiftUI

struct SettingsView: View {
    var body: some View {
        ResultsScrollView { AllSettings() }
    }
}

/// Every setting there is, the same on the Settings page and in the menu bar panel.
struct AllSettings: View {
    /// In the panel, which is narrow and closes when the menu bar icon goes.
    var inPanel = false
    /// Called when the menu bar icon is turned off in the panel, so there's still something to see.
    var leavingPanel: () -> Void = {}

    var body: some View {
        Group {
            SettingsCard(title: "Menu bar", inPanel: inPanel) { MenuBarSettings(leavingPanel: inPanel ? leavingPanel : {}) }
            SettingsCard(title: "Smarter tidying", inPanel: inPanel) { SmarterTidyingSettings() }
            SettingsCard(title: "Updates", inPanel: inPanel) { UpdateSettings(inPanel: inPanel) }
        }
        .toggleStyle(.switch)
    }
}

private struct SettingsCard<Content: View>: View {
    let title: LocalizedStringKey
    let inPanel: Bool
    @ViewBuilder let content: Content

    var body: some View {
        let stack = VStack(alignment: .leading, spacing: inPanel ? 12 : 14) {
            Text(title).font(inPanel ? .headline : .title2.bold()).accessibilityAddTraits(.isHeader)
            content
        }
        if inPanel { stack.padding(14).menuCard() } else { stack.card() }
    }
}

private struct MenuBarSettings: View {
    let leavingPanel: () -> Void
    @AppStorage(SettingsKey.menuBar) private var menuBar = true
    @AppStorage(SettingsKey.menuBarShowsSpace) private var showsSpace = false
    @AppStorage(SettingsKey.warnBelowGB) private var warnBelow = 20
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Toggle(isOn: Binding(get: { menuBar }, set: { on in
            if !on { leavingPanel() }
            menuBar = on
        })) {
            Text("Show in the menu bar").frame(maxWidth: .infinity, alignment: .leading)
        }
        Text("Legroom stays open when you close the window and checks available space every minute. Without the menu bar icon, it’s in the Dock instead.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) { statusKeys }
            VStack(alignment: .leading, spacing: 8) { statusKeys }
        }
        Divider()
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
        .disabled(!menuBar)
    }

    @ViewBuilder private var statusKeys: some View {
        StatusKey(status: .high, caption: "20% or more available")
        StatusKey(status: .medium, caption: "10% to under 20% available")
        StatusKey(status: .low, caption: "Under 10% or below warning limit")
    }
}

private struct UpdateSettings: View {
    let inPanel: Bool
    @AppStorage(SettingsKey.autoUpdate) private var autoUpdate = true

    var body: some View {
        Toggle(isOn: $autoUpdate) {
            Text("Check for updates every day").frame(maxWidth: .infinity, alignment: .leading)
        }
        Divider()
        HStack {
            Text("Version \(Updater.shared.currentVersion)")
            Spacer()
            // Each asks in its own window.
            if inPanel { MenuUpdateButton() } else { Button("Check for Updates…") { Updater.shared.check(userInitiated: true) } }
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
