import SwiftUI

/// Non-sizing probes for the navigation regression tests. No readers in release builds.
enum LayoutMarker: Hashable {
    case navigation, banner, title, subtitle, artwork, content(Page)
}

#if DEBUG
struct LayoutFrames: PreferenceKey {
    static let defaultValue: [LayoutMarker: CGRect] = [:]

    static func reduce(value: inout [LayoutMarker: CGRect], nextValue: () -> [LayoutMarker: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}
#endif

extension View {
    func layoutMarker(_ marker: LayoutMarker, active: Bool = true) -> some View {
        #if DEBUG
        background {
            if active {
                GeometryReader { geometry in
                    Color.clear.preference(key: LayoutFrames.self, value: [marker: geometry.frame(in: .global)])
                }
            }
        }
        #else
        self
        #endif
    }
}
