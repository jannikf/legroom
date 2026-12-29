import AppKit
import LegroomCore

enum PassengerStatus: CaseIterable {
    case high, medium, low, unknown

    init(usage: VolumeUsage?, warnBelowGB: Int) {
        guard let usage else { self = .unknown; return }
        self.init(available: usage.available, total: usage.total)
        if self != .unknown, usage.available / 1_000_000_000 < warnBelowGB { self = .low }
    }

    init(available: Int64, total: Int64) {
        guard total > 0, (0...total).contains(available) else { self = .unknown; return }
        // Round the thresholds up to the first whole byte at or above the cutoff.
        if available >= total / 5 + (total % 5 == 0 ? 0 : 1) { self = .high }
        else if available >= total / 10 + (total % 10 == 0 ? 0 : 1) { self = .medium }
        else { self = .low }
    }

    var title: String {
        switch self {
        case .high: String(localized: "Plenty of space")
        case .medium: String(localized: "Space is getting tight")
        case .low: String(localized: "Low disk space")
        case .unknown: String(localized: "Storage unavailable")
        }
    }

    /// The icon with an amount next to it, a little smaller than the clock so it doesn't crowd the menu bar.
    func icon(beside amount: String?) -> NSImage {
        let icon = icon
        guard let amount else { return icon }
        let text = NSAttributedString(string: amount, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.black,
        ])
        let gap: CGFloat = 7, size = text.size()
        let image = NSImage(size: NSSize(width: icon.size.width + gap + ceil(size.width), height: icon.size.height), flipped: false) { _ in
            icon.draw(in: NSRect(origin: .zero, size: icon.size))
            text.draw(at: NSPoint(x: icon.size.width + gap, y: (icon.size.height - size.height) / 2))
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Same footprint in every state so nearby menu items never shift.
    var icon: NSImage {
        let image = NSImage(size: NSSize(width: 27, height: 18), flipped: false) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.saveGState()
            defer { c.restoreGState() }
            c.translateBy(x: 0, y: 18)
            c.scaleBy(x: 0.5, y: -0.5)
            c.setFillColor(NSColor.black.cgColor)
            c.setStrokeColor(NSColor.black.cgColor)
            c.setLineCap(.round)

            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
                c.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
                                 cornerWidth: r, cornerHeight: r, transform: nil))
                c.fillPath()
            }

            // Continuous outline, with a transparent face under the swept fringe.
            c.addPath(CGPath(roundedRect: CGRect(x: 3, y: 2, width: 30, height: 32),
                             cornerWidth: 13, cornerHeight: 13, transform: nil))
            c.move(to: CGPoint(x: 7, y: 13))
            c.addLine(to: CGPoint(x: 26, y: 9))
            c.addQuadCurve(to: CGPoint(x: 29, y: 15), control: CGPoint(x: 29, y: 10))
            c.addLine(to: CGPoint(x: 29, y: 20))
            c.addCurve(to: CGPoint(x: 7, y: 20), control1: CGPoint(x: 29, y: 34),
                       control2: CGPoint(x: 7, y: 34))
            c.closePath()
            c.drawPath(using: .eoFill)
            box(0, 17, 6, 8, 3)
            box(30, 17, 6, 8, 3)

            switch self {
            case .high:
                box(6, 14, 24, 3, 1)
                box(8, 14, 9, 7, 3)
                box(19, 14, 9, 7, 3)
                c.setLineWidth(3)
                c.move(to: CGPoint(x: 14, y: 24))
                c.addQuadCurve(to: CGPoint(x: 22, y: 24), control: CGPoint(x: 18, y: 28))
                c.strokePath()
            case .medium, .unknown:
                for x: CGFloat in [13, 23] {
                    box(x - 4, 15, 8, 3, 1.5)
                    box(x - 1.5, 16, 3, 5, 1.5)
                }
                box(14, 24, 8, 3, 1.5)
            case .low:
                // Squinting under pressure. Keep a clear gap above the frown.
                c.setLineWidth(3)
                c.setLineJoin(.round)
                for x: CGFloat in [11, 25] {
                    c.move(to: CGPoint(x: x, y: 15))
                    c.addLine(to: CGPoint(x: x < 18 ? 15 : 21, y: 17.5))
                    c.addLine(to: CGPoint(x: x, y: 20))
                }
                c.move(to: CGPoint(x: 14, y: 26))
                c.addQuadCurve(to: CGPoint(x: 22, y: 26), control: CGPoint(x: 18, y: 21))
                c.strokePath()
            }

            switch self {
            case .high, .medium:
                if self == .high { box(40, 6, 14, 6, 2) }
                box(40, 15, 14, 6, 2)
                box(40, 24, 14, 6, 2)
            case .low:
                box(44, 4, 6, 18, 3)
                box(44, 25, 6, 6, 3)
            case .unknown:
                box(40, 16, 14, 4, 2)
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
