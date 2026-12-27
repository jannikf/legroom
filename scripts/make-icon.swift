// From the project root:
// swiftc Sources/Legroom/LegroomLogo.swift scripts/make-icon.swift -o .build/make-icon
// .build/make-icon
import AppKit

@main
struct MakeLegroomIcon {
    static func main() throws {
        let files = FileManager.default
        let work = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let iconset = work.appendingPathComponent("Legroom.iconset")
        try files.createDirectory(at: iconset, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }

        for size in [16, 32, 128, 256, 512] {
            try render(LegroomLogo.badge(size: CGFloat(size), inset: 0.1), pixels: size)
                .write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
            try render(LegroomLogo.badge(size: CGFloat(size * 2), inset: 0.1), pixels: size * 2)
                .write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
        }

        let iconutil = Process()
        iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
        try iconutil.run()
        iconutil.waitUntilExit()
        guard iconutil.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }

        try render(LegroomLogo.badge(size: 512), pixels: 512)
            .write(to: URL(fileURLWithPath: "Resources/LegroomLogo.png"))
        try render(boardingPass(), pixels: 1600, height: 400)
            .write(to: URL(fileURLWithPath: "docs/images/boarding-pass.png"))
    }

    static func boardingPass() -> NSImage {
        NSImage(size: NSSize(width: 800, height: 200), flipped: false) { rect in
            let ticket = NSBezierPath(roundedRect: rect, xRadius: 22, yRadius: 22)
            for y in [0, 200] {
                ticket.appendOval(in: NSRect(x: 606, y: y - 14, width: 28, height: 28))
            }
            ticket.windingRule = .evenOdd
            NSBezierPath(rect: rect).addClip()
            ticket.addClip()
            LegroomLogo.cream.setFill()
            rect.fill()
            LegroomLogo.ink.setFill()
            NSRect(x: 620, y: 0, width: 180, height: 200).fill()
            for y in stride(from: 24, through: 176, by: 8) {
                NSGraphicsContext.current?.cgContext.clear(CGRect(x: 619, y: y - 2, width: 2, height: 4))
            }
            LegroomLogo.badge(size: 148).draw(in: NSRect(x: 26, y: 26, width: 148, height: 148))

            func label(_ text: String, x: CGFloat, y: CGFloat, font: NSFont,
                       color: NSColor, spacing: CGFloat = 0) {
                (text as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
                    .font: font, .foregroundColor: color, .kern: spacing
                ])
            }
            let heavy = NSFont.systemFont(ofSize: 88, weight: .black)
            label("Legroom", x: 200, y: 66, font: heavy, color: LegroomLogo.ink, spacing: -1.5)
            label("Your Mac deserves an exit row.", x: 206, y: 36,
                  font: .systemFont(ofSize: 25, weight: .medium), color: LegroomLogo.ink)
            label("SEAT", x: 679, y: 125, font: .monospacedSystemFont(ofSize: 18, weight: .bold),
                  color: LegroomLogo.marigold, spacing: 6)
            label("29B", x: 650, y: 47, font: .monospacedSystemFont(ofSize: 66, weight: .bold),
                  color: LegroomLogo.cream)
            return true
        }
    }

    static func render(_ image: NSImage, pixels: Int, height: Int? = nil) throws -> Data {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: height ?? pixels,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                            isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            throw CocoaError(.fileWriteUnknown)
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let rect = NSRect(x: 0, y: 0, width: pixels, height: height ?? pixels)
        context.cgContext.clear(rect)
        image.draw(in: rect)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }
}
