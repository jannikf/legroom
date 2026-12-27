import AppKit

/// Seat 29B. Bear Hug, with both arms wrapped around the knees.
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

        let pine = NSColor(srgbRed: 27/255, green: 120/255, blue: 90/255, alpha: 1)
        c.saveGState()
        if relaxed {
            // Elbows out, hands tucked behind the head.
            c.translateBy(x: 49, y: 45)
            c.rotate(by: -0.14)
            c.translateBy(x: -50, y: -38)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            for mirror in [false, true] {
                c.saveGState()
                if mirror {
                    c.translateBy(x: 100, y: 0)
                    c.scaleBy(x: -1, y: 1)
                }
                c.setStrokeColor(cream.cgColor)
                c.setLineWidth(12)
                c.move(to: CGPoint(x: 31, y: 76))
                c.addLine(to: CGPoint(x: 5, y: 36))
                c.addLine(to: CGPoint(x: 36, y: 23))
                c.strokePath()
                c.setStrokeColor(marigold.cgColor)
                c.setLineWidth(22)
                c.move(to: CGPoint(x: 20, y: 60))
                c.addLine(to: CGPoint(x: 36, y: 86))
                c.strokePath()
                c.restoreGState()
            }
            rect(marigold, 18, 69, 64, 78, 26)
            rect(cream, 40, 54, 20, 25, 10)
            c.translateBy(x: 50, y: 38)
            c.rotate(by: -0.09)
            c.scaleBy(x: 0.71, y: 0.71)
            c.translateBy(x: -50, y: -41)
        } else {
            rect(pine, 11, 51, 78, 61, 24)
            rect(cream, 41, 43, 18, 15, 7.5)
            c.translateBy(x: 50, y: 5)
            c.scaleBy(x: 0.76, y: 0.76)
            c.translateBy(x: -50, y: -6)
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
        } else {
            for x: CGFloat in [35, 65] {
                let width: CGFloat = small ? 10 : 8
                rect(ink, x - width / 2, 39, width, 14, 4)
                rect(ink, x - 10, 37, 20, small ? 7 : 5, 2.5)
            }
            rect(ink, 42, 61, 16, small ? 7 : 5, 3)
        }
        c.restoreGState()
        guard !relaxed else { return }

        // Draw the same knee and arm on both sides of the centre line.
        for mirror in [false, true] {
            c.saveGState()
            if mirror {
                c.translateBy(x: 100, y: 0)
                c.scaleBy(x: -1, y: 1)
            }
            c.setLineCap(.round)
            c.setFillColor(ink.cgColor)
            c.move(to: CGPoint(x: 18, y: 105))
            c.addLine(to: CGPoint(x: 14, y: 57))
            c.addCurve(to: CGPoint(x: 44, y: 54), control1: CGPoint(x: 12, y: 36),
                       control2: CGPoint(x: 42, y: 36))
            c.addLine(to: CGPoint(x: 49, y: 105))
            c.fillPath()
            if !small {
                c.setStrokeColor(pine.cgColor)
                c.setLineWidth(3.5)
                c.move(to: CGPoint(x: 22, y: 56))
                c.addQuadCurve(to: CGPoint(x: 30, y: 50), control: CGPoint(x: 23, y: 50))
                c.strokePath()
                c.setLineWidth(4)
                c.move(to: CGPoint(x: 25, y: 91))
                c.addLine(to: CGPoint(x: 38, y: 89))
                c.strokePath()
            }
            c.setStrokeColor(cream.cgColor)
            c.setLineWidth(11)
            c.move(to: CGPoint(x: 11, y: 59))
            c.addQuadCurve(to: CGPoint(x: 20, y: 81), control: CGPoint(x: 4, y: 81))
            c.addLine(to: CGPoint(x: 41, y: 78))
            c.strokePath()
            rect(cream, 33, 70, 15, 15, 7)
            c.restoreGState()
        }
    }
}
