// The picture behind the icons in the disk image. From the project root:
// swiftc Sources/Legroom/LegroomLogo.swift scripts/make-dmg-background.swift -o .build/make-dmg-background
// .build/make-dmg-background
import AppKit

@main
struct MakeDiskImageBackground {
    // Taller than the window, so a slimmer title bar never shows white below the clouds.
    static let size = NSSize(width: 640, height: 460)

    static func main() throws {
        // Finder picks the sharp version on Retina screens when both sizes are in one TIFF.
        let picture = NSImage(size: size)
        for scale in [1, 2] { picture.addRepresentation(try render(scale: scale)) }
        let folder = URL(fileURLWithPath: "Resources/DiskImage")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let tiff = picture.tiffRepresentation(using: .lzw, factor: 0) else { throw CocoaError(.fileWriteUnknown) }
        try tiff.write(to: folder.appendingPathComponent("background.tiff"))
    }

    static func render(scale: Int) throws -> NSBitmapImageRep {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                                         pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { throw CocoaError(.fileWriteUnknown) }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let c = context.cgContext
        c.concatenate(c.ctm.inverted())
        c.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        c.translateBy(x: 0, y: size.height)
        c.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        draw(c)
        return rep
    }

    static func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    static func draw(_ c: CGContext) {
        color(0xA4DFFA).setFill()
        CGRect(origin: .zero, size: size).fill()

        // Sun, half behind the clouds.
        c.setFillColor(LegroomLogo.marigold.cgColor)
        c.fillEllipse(in: CGRect(x: 548, y: 44, width: 58, height: 58))

        func clouds(_ color: NSColor, base: CGFloat, _ puffs: [(x: CGFloat, r: CGFloat)]) {
            c.setFillColor(color.cgColor)
            for puff in puffs {
                c.fillEllipse(in: CGRect(x: puff.x - puff.r, y: base - puff.r, width: puff.r * 2, height: puff.r * 2))
            }
            c.fill(CGRect(x: 0, y: base, width: size.width, height: size.height - base))
        }
        clouds(color(0xD3F0FD), base: 292, [(20, 62), (110, 44), (205, 70), (320, 46), (420, 62), (520, 48), (615, 74)])
        clouds(.white, base: 352, [(0, 46), (78, 58), (166, 46), (246, 42), (330, 54), (420, 50), (500, 44), (570, 40), (635, 58)])

        // The plane flies from the app to the folder.
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 252, y: 226))
        path.addCurve(to: CGPoint(x: 334, y: 192), control1: CGPoint(x: 290, y: 232), control2: CGPoint(x: 344, y: 226))
        path.addCurve(to: CGPoint(x: 309, y: 206), control1: CGPoint(x: 326, y: 166), control2: CGPoint(x: 292, y: 182))
        path.addQuadCurve(to: CGPoint(x: 364, y: 199), control: CGPoint(x: 328, y: 230))
        c.setStrokeColor(LegroomLogo.ink.withAlphaComponent(0.6).cgColor)
        c.setLineWidth(2.2)
        c.setLineCap(.round)
        c.setLineDash(phase: 0, lengths: [4, 7])
        c.addPath(path)
        c.strokePath()

        let symbol = NSImage(systemSymbolName: "airplane", accessibilityDescription: nil)!
            .withSymbolConfiguration(.init(pointSize: 30, weight: .bold)
                .applying(.init(paletteColors: [LegroomLogo.ink])))!
        c.saveGState()
        c.translateBy(x: 381, y: 187)
        c.rotate(by: -.pi / 6)
        symbol.draw(in: CGRect(x: -symbol.size.width / 2, y: -symbol.size.height / 2,
                               width: symbol.size.width, height: symbol.size.height),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        c.restoreGState()

        func centered(_ text: String, y: CGFloat, font: NSFont, kern: CGFloat = 0) {
            let line = NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: LegroomLogo.ink, .kern: kern
            ])
            line.draw(at: CGPoint(x: (size.width - line.size().width) / 2, y: y))
        }
        centered("Your Mac deserves an exit row.", y: 34, font: .systemFont(ofSize: 27, weight: .black), kern: -0.4)
        centered("Drag Legroom to the Applications folder.", y: 72, font: .systemFont(ofSize: 15, weight: .medium))
    }
}
