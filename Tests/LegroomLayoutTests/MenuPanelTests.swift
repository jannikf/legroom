import LegroomCore
import SwiftUI
import Testing
@testable import Legroom

@MainActor
@Test func menuPanelKeepsItsSizeAcrossStorageLevels() {
    _ = NSApplication.shared
    let model = AppModel(isDemo: true)
    let host = NSHostingView(rootView: MenuBarPanel(model: model))
    let baseline = host.fittingSize
    #expect(baseline.width == 380)
    #expect(baseline.height < 600)
    for free: Int64 in [1_234_000_000_000, 300_000_000_000, 512] {
        model.setUsage(VolumeUsage(total: 2_000_000_000_000, free: free, dataUsed: 0))
        host.rootView = MenuBarPanel(model: model)
        #expect(host.fittingSize == baseline)
    }
}

@MainActor
private func dialog(_ title: String, choices: Int) -> UpdateDialog {
    UpdateDialog(title: title, text: "Text", notes: nil, choices: (0..<choices).map { .init(title: "\(title) \($0)", response: .init(100 + $0)) })
}

/// Waits until the updater has something to show in the panel.
@MainActor
private func ask(_ updater: Updater, _ dialog: UpdateDialog) async -> Task<NSApplication.ModalResponse, Never> {
    let answer = Task { await updater.askInPanel(dialog) }
    while updater.panelDialog == nil { await Task.yield() }
    return answer
}

@MainActor
@Test func updateQuestionsAreAnsweredInThePanel() async throws {
    let updater = Updater()
    let answer = await ask(updater, dialog("New", choices: 2))
    // Closing the panel isn't an answer to a new version.
    updater.panelClosed()
    let shown = try #require(updater.panelDialog)
    shown.choose(.init(101))
    // A second click does nothing.
    shown.choose(.init(100))
    #expect(await answer.value == .init(101))
    #expect(updater.panelDialog == nil)

    let news = await ask(updater, dialog("Up to date", choices: 1))
    updater.panelClosed()
    #expect(updater.panelDialog == nil)
    _ = await news.value
}

/// macOS doesn't shrink the open panel, so a shorter page would come loose from the menu bar.
@MainActor
@Test func panelKeepsItsSizeInSettings() {
    _ = NSApplication.shared
    for model in [AppModel(isDemo: true), AppModel(isDemo: false, archive: Archive(folder: FileManager.default.temporaryDirectory.appending(path: "legroom-\(UUID().uuidString)")))] {
        let overview = NSHostingView(rootView: MenuBarPanel(model: model)).fittingSize
        #expect(NSHostingView(rootView: MenuBarPanel(model: model, showsSettings: true)).fittingSize == overview)
        // Settings has to fit in the shortest panel too.
        #expect(overview.height > 281)
    }
}
