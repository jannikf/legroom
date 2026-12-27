import LegroomCore
import SwiftUI

enum Theme {
    static let accent = adaptive(0x1F6B4F, 0x6FCFA6)
    static let workspace = adaptive(0xF6F5F0, 0x141815)
    static let surface = adaptive(0xFFFFFF, 0x1C211E)
    static let border = adaptive(0xE3E1D8, 0x2C332F)
    static let track = adaptive(0xE9E7DF, 0x2A302C)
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
        case .photos: Theme.adaptive(0x257DE0, 0x338CED)
        case .applications: Theme.adaptive(0xF47230, 0xE76624)
        case .files: Theme.adaptive(0x00B894, 0x00A888)
        case .appData: Theme.adaptive(0xF2A600, 0xD28E05)
        case .developer: Theme.adaptive(0xEE7FAC, 0xE24D8B)
        case .system: Theme.adaptive(0x008A17, 0x0AAC23)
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
            .background(Theme.surface, in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border) }
    }
}
