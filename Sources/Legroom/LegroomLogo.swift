import AppKit

/// The mark: a seat from the side, and the room in front of it.
enum LegroomLogo {
    static let pine = NSColor(srgbRed: 0.07, green: 0.27, blue: 0.20, alpha: 1)
    static let pineLight = NSColor(srgbRed: 0.13, green: 0.44, blue: 0.33, alpha: 1)
    static let cream = NSColor(srgbRed: 0.98, green: 0.95, blue: 0.88, alpha: 1)
    static let marigold = NSColor(srgbRed: 0.96, green: 0.72, blue: 0.20, alpha: 1)

    static func badge(size: CGFloat, inset: CGFloat = 0) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let box = rect.insetBy(dx: size * inset, dy: size * inset)
            let shape = NSBezierPath(roundedRect: box, xRadius: box.width * 0.225, yRadius: box.width * 0.225)
            NSGradient(starting: pineLight, ending: pine)?.draw(in: shape, angle: -90)

            func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                NSPoint(x: box.minX + box.width * x, y: box.minY + box.height * y)
            }
            func stroke(_ color: NSColor, _ width: CGFloat, _ draw: (NSBezierPath) -> Void) {
                let path = NSBezierPath()
                path.lineWidth = box.width * width
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                draw(path)
                color.setStroke()
                path.stroke()
            }
            // Backrest and cushion in one stroke, then the leg.
            stroke(cream, 0.13) {
                $0.move(to: point(0.24, 0.76))
                $0.line(to: point(0.32, 0.42))
                $0.line(to: point(0.56, 0.42))
            }
            stroke(cream, 0.055) {
                $0.move(to: point(0.42, 0.38))
                $0.line(to: point(0.42, 0.22))
            }
            // The legroom.
            stroke(marigold, 0.05) {
                $0.move(to: point(0.54, 0.22))
                $0.line(to: point(0.82, 0.22))
                $0.move(to: point(0.61, 0.285))
                $0.line(to: point(0.54, 0.22))
                $0.line(to: point(0.61, 0.155))
                $0.move(to: point(0.75, 0.285))
                $0.line(to: point(0.82, 0.22))
                $0.line(to: point(0.75, 0.155))
            }
            return true
        }
    }
}
