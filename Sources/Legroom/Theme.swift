import LegroomCore
import SwiftUI

enum Theme {
    static let accent = adaptive(0x1F6B4F, 0x6FCFA6)
    static let workspace = adaptive(0xFBF8EF, 0x10231F)
    static let surface = adaptive(0xFFFFFF, 0x19342C)
    static let border = adaptive(0xE3E1D8, 0x325146)
    static let track = adaptive(0xD9E8EB, 0x446159)
    /// Boxes in the disk map. Pale enough for the text on them.
    static let map = adaptive(0xCFE3D8, 0x2C5443)
    static let marigold = Color(nsColor: LegroomLogo.marigold)

    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor(hex: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                  blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

extension Int64 {
    /// "12.6 GB", the way Finder writes it.
    var sizeText: String { formatted(.byteCount(style: .file)) }
}

extension Breakdown.Part {
    var title: LocalizedStringKey {
        switch self {
        case .photos: "Photos"
        case .applications: "Apps"
        case .files: "Your files and folders"
        case .appData: "App data"
        case .developer: "Xcode and simulators"
        case .system: "macOS and shared"
        case .unread: "Couldn’t read"
        case .purgeable: "Cleared when needed"
        case .free: "Free now"
        }
    }

    /// Fixed per part, in an order whose neighbours stay apart for colour-blind readers.
    var color: Color {
        switch self {
        case .photos: Theme.adaptive(0x398EEB, 0x338CED)
        case .applications: Theme.adaptive(0xFF785C, 0xE76624)
        case .files: Theme.adaptive(0x00B894, 0x00A888)
        case .appData: Theme.adaptive(0xF2A600, 0xD28E05)
        case .developer: Theme.adaptive(0x9875F4, 0xB497FF)
        case .system: Theme.adaptive(0xE95C9B, 0xF477AD)
        case .unread: Theme.adaptive(0x8A8D8B, 0x7E8581)
        case .purgeable: Theme.adaptive(0xBFD9CC, 0x3B5F50)
        case .free: Theme.track
        }
    }
}

extension View {
    func card() -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.border) }
    }
}

extension Theme {
    static let ink = Color(nsColor: LegroomLogo.ink)
    static let cream = Color(nsColor: LegroomLogo.cream)
    static let sky = Color(nsColor: NSColor(hex: 0xA4DFFA))
    static let mint = Color(nsColor: NSColor(hex: 0x9BE6C4))
    static let peach = Color(nsColor: NSColor(hex: 0xFFB697))
    static let lavender = Color(nsColor: NSColor(hex: 0xC9BCFC))
    static let pine = Color(nsColor: NSColor(hex: 0x176B4F))
}

struct CabinIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .frame(width: 36, height: 36)
            .background(color, in: .rect(cornerRadius: 11))
            .accessibilityHidden(true)
    }
}

extension Rule.Action {
    var tint: Color {
        switch self {
        case .delete: Theme.mint
        case .bin: Theme.peach
        case .manual: Theme.lavender
        }
    }
}

struct CabinButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.cream)
            .padding(.horizontal, 17)
            .frame(minHeight: 36)
            .background(Theme.pine, in: .capsule)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
