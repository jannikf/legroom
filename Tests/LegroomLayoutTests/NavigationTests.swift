#if DEBUG
import SwiftUI
import Testing
import LegroomCore
@testable import Legroom

@MainActor
private final class Measurements {
    var frames: [LayoutMarker: CGRect] = [:]
}

@MainActor
@Test func switchingPagesKeepsTheWindowLayoutStable() async throws {
    _ = NSApplication.shared
    let model = AppModel(isDemo: true)
    let measurements = Measurements()
    func results(_ page: Page) -> some View {
        ResultsView(model: model, page: .constant(page))
            .onPreferenceChange(LayoutFrames.self) { frames in
                MainActor.assumeIsolated { measurements.frames = frames }
            }
    }
    let host = NSHostingView(rootView: results(.overview))
    host.sizingOptions = []
    let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    for size in [CGSize(width: 820, height: 560), CGSize(width: 980, height: 700),
                 CGSize(width: 1080, height: 800), CGSize(width: 1440, height: 900)] {
        window.setContentSize(size)
        var baseline: [LayoutMarker: CGRect] = [:]
        for page in Page.allCases + [.clear, .overview] {
            host.rootView = results(page)
            host.layoutSubtreeIfNeeded()
            await Task.yield()
            host.layoutSubtreeIfNeeded()
            let frames = measurements.frames
            let title = try #require(frames[.title])
            let banner = try #require(frames[.banner])
            let content = try #require(frames[.content(page)])
            #expect(host.frame.size == size)
            #expect(banner.width == size.width - 48)
            #expect(banner.height == 144)
            #expect(content.minY == banner.maxY + 16)
            #expect(content.maxY == size.height)
            #expect(frames[.artwork] != nil)
            #expect(frames[.navigation] != nil)
            if baseline.isEmpty { baseline = frames }
            for key in [LayoutMarker.navigation, .artwork, .banner] {
                #expect(frames[key] == baseline[key], "Moved on \(page) at \(size)")
            }
            #expect(content == baseline[.content(.overview)])
            let subtitle = try #require(frames[.subtitle])
            #expect(subtitle.origin == baseline[.subtitle]?.origin)
            #expect(subtitle.height == baseline[.subtitle]?.height)
            #expect(title.origin == baseline[.title]?.origin)
            #expect(title.height == baseline[.title]?.height)
        }
    }
}


@MainActor
@Test func scanPanelStaysAnchored() async throws {
    _ = NSApplication.shared
    let model = AppModel(isDemo: true)
    let measurements = Measurements()
    func panel(scanning: Bool) -> some View {
        Group {
            if scanning { ScanningView(model: model) }
            else { WelcomeView(model: model) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onPreferenceChange(LayoutFrames.self) { frames in
            MainActor.assumeIsolated { measurements.frames = frames }
        }
    }
    let host = NSHostingView(rootView: panel(scanning: false))
    host.sizingOptions = []
    let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    for size in [CGSize(width: 820, height: 560), CGSize(width: 1080, height: 800)] {
        window.setContentSize(size)
        host.rootView = panel(scanning: false)
        host.layoutSubtreeIfNeeded()
        await Task.yield()
        let welcome = try #require(measurements.frames[.banner])
        host.rootView = panel(scanning: true)
        host.layoutSubtreeIfNeeded()
        await Task.yield()
        #expect(measurements.frames[.banner] == welcome)
    }
}

@MainActor
@Test func settingsOpenBeforeTheFirstScan() async throws {
    _ = NSApplication.shared
    let model = AppModel(isDemo: false, archive: Archive(folder: FileManager.default.temporaryDirectory.appending(path: "legroom-\(UUID().uuidString)")))
    #expect(model.phase == .welcome)
    let measurements = Measurements()
    func root(_ page: Page) -> some View {
        RootView(model: model, page: .constant(page))
            .onPreferenceChange(LayoutFrames.self) { frames in
                MainActor.assumeIsolated { measurements.frames = frames }
            }
    }
    let host = NSHostingView(rootView: root(.settings))
    host.sizingOptions = []
    let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    window.setContentSize(CGSize(width: 820, height: 560))
    host.layoutSubtreeIfNeeded()
    await Task.yield()
    #expect(measurements.frames[.content(.settings)] != nil)
    let navigation = try #require(measurements.frames[.navigation])
    #expect(navigation.width == host.frame.width - 48)

    // Leaving Settings leads back to the introduction.
    host.rootView = root(.overview)
    host.layoutSubtreeIfNeeded()
    await Task.yield()
    #expect(measurements.frames[.navigation] == nil)
}
#endif

@Test func legroomCanAlwaysBeReached() {
    #expect(DockIcon.policy(showsInMenuBar: true) == .accessory)
    #expect(DockIcon.policy(showsInMenuBar: false) == .regular)
}
