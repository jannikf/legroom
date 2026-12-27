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
