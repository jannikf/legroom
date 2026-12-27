import SwiftUI

struct SettingsView: View {
    @AppStorage(SettingsKey.autoUpdate) private var autoUpdate = true

    var body: some View {
        ResultsScrollView {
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
