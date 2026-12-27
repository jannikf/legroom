import AppKit

/// Seat 29B. A passenger peeking over two knees.
enum LegroomLogo {
    static let marigold = NSColor(srgbRed: 0.96, green: 0.72, blue: 0.20, alpha: 1)
    static let ink = NSColor(srgbRed: 0.025, green: 0.19, blue: 0.15, alpha: 1)
    static let cream = NSColor(srgbRed: 1, green: 0.97, blue: 0.86, alpha: 1)

    static func badge(size: CGFloat, inset: CGFloat = 0) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.saveGState()
            defer { c.restoreGState() }
            let box = rect.insetBy(dx: size * inset, dy: size * inset)
            c.translateBy(x: box.minX, y: box.maxY)
            c.scaleBy(x: box.width / 100, y: -box.height / 100)
            c.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 100, height: 100),
                             cornerWidth: 22, cornerHeight: 22, transform: nil))
            c.clip()
            c.setFillColor(marigold.cgColor)
            c.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            drawPassenger(c, small: box.width < 48)
            return true
        }
    }

    /// Shared with the cabin windows. The drawing uses a 100-unit square, y down.
    static func drawPassenger(_ c: CGContext, small: Bool = false, relaxed: Bool = false) {
        func rect(_ color: NSColor, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
            c.setFillColor(color.cgColor)
            c.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
                             cornerWidth: r, cornerHeight: r, transform: nil))
            c.fillPath()
        }

        // Hair, ears and face.
        c.saveGState()
        c.clip(to: CGRect(x: 0, y: 0, width: 100, height: 49))
        rect(ink, 13, 6, 74, 62, 31)
        c.restoreGState()
        rect(cream, 9, 39, 82, 15, 7.5)
        rect(cream, 19, 20, 62, 56, 24)
        if !small {
            c.saveGState()
            c.translateBy(x: 21, y: 16)
            c.rotate(by: -0.16)
            rect(ink, 0, 0, 50, 16, 8)
            c.restoreGState()
        }
        if relaxed {
            rect(ink, 21, 38, 58, 6, 3)
            rect(ink, 23, 38, 24, 17, 8)
            rect(ink, 53, 38, 24, 17, 8)
            rect(ink, 41, 60, 18, 9, 5)
            rect(cream, 40, 57, 20, 7, 3)
            rect(marigold, 6, 75, 88, 44, 22)
            rect(cream, 40, 70, 20, 14, 7)
        } else {
            for x: CGFloat in [35, 65] {
                let width: CGFloat = small ? 10 : 8
                rect(ink, x - width / 2, 39, width, 14, 4)
                rect(ink, x - 10, 37, 20, small ? 7 : 5, 2.5)
            }
            rect(ink, 42, 61, 16, small ? 7 : 5, 3)
            // Both knees run off the edge. Leave a clear gap under the mouth.
            rect(ink, -5, 59, 45, 74, 22.5)
            rect(ink, 60, 59, 45, 74, 22.5)
            if !small {
                for x: CGFloat in [9, 16, 23, 77, 84, 91] {
                    rect(cream, x - 2.5, 60, 5, 11, 2.5)
                }
            }
        }
    }
}
