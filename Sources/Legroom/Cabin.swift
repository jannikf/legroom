import SwiftUI

/// The passenger gets the exit row when at least a fifth of the disk is free.
enum CabinScene {
    case cramped, roomy, luggage, folders, settings

    var backdrop: Color {
        switch self {
        case .cramped: Theme.marigold
        case .roomy: Theme.sky
        case .luggage: Theme.peach
        case .folders: Theme.mint
        case .settings: Theme.lavender
        }
    }
}

struct CabinBanner<Content: View>: View {
    let scene: CabinScene
    var height: CGFloat = 170
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6, content: content)
                .padding(.leading, 28)
                .padding(.vertical, 18)
                .frame(maxWidth: 420, alignment: .leading)
            FlightPath()
                .frame(height: 96)
                .layoutPriority(-1)
                .accessibilityHidden(true)
            CabinArt(scene: scene)
                .aspectRatio(2, contentMode: .fit)
                .frame(width: height * 2, height: height)
                .layoutMarker(.artwork)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .foregroundStyle(Theme.ink)
        .background(scene.backdrop, in: .rect(cornerRadius: 23))
        .clipShape(.rect(cornerRadius: 23))
        .layoutMarker(.banner)
    }
}

private struct FlightPath: View {
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            if width > 135 {
                Path { path in
                    path.move(to: CGPoint(x: 4, y: 77))
                    path.addCurve(to: CGPoint(x: width * 0.52, y: 41),
                                  control1: CGPoint(x: width * 0.2, y: 78),
                                  control2: CGPoint(x: width * 0.6, y: 70))
                    path.addCurve(to: CGPoint(x: width * 0.38, y: 60),
                                  control1: CGPoint(x: width * 0.4, y: 10),
                                  control2: CGPoint(x: width * 0.24, y: 48))
                    path.addQuadCurve(to: CGPoint(x: width - 36, y: 34),
                                      control: CGPoint(x: width * 0.55, y: 74))
                }
                .stroke(Theme.ink.opacity(0.58), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [4, 6]))
                Image(systemName: "airplane")
                    .font(.system(size: 27, weight: .bold))
                    .rotationEffect(.degrees(-32))
                    .position(x: width - 17, y: 23)
            }
        }
    }
}

/// The panel shows two of the three windows from the main banner.
struct CabinArt: View {
    let scene: CabinScene
    var compact = false

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / (compact ? 221 : 340), y: size.height / 170)
            let first = compact && scene != .roomy ? 1 : 0
            for index in first..<(compact ? first + 2 : 3) {
                var window = context
                window.translateBy(x: 12 + CGFloat(index - first) * 107, y: 21)
                drawWindow(&window, index: index)
            }
        }
    }

    private func drawWindow(_ context: inout GraphicsContext, index: Int) {
        let frame = Path(roundedRect: CGRect(x: 0, y: 0, width: 90, height: 128), cornerRadius: 43)
        var shadow = context
        shadow.translateBy(x: 0, y: 4)
        shadow.fill(frame, with: .color(Theme.ink.opacity(0.18)))
        context.fill(frame, with: .color(Theme.cream))
        let glass = Path(roundedRect: CGRect(x: 7, y: 7, width: 76, height: 114), cornerRadius: 37)
        context.clip(to: glass)
        context.fill(glass, with: .color(Theme.ink))
        context.translateBy(x: 0, y: 5)
        context.clip(to: glass)
        if index == 1 {
            context.fill(glass, with: .color(Theme.pine))
            switch scene {
            case .cramped, .roomy:
                context.withCGContext { cg in
                    cg.translateBy(x: 0, y: 18)
                    cg.scaleBy(x: 0.9, y: 0.9)
                    LegroomLogo.drawPassenger(cg, relaxed: scene == .roomy)
                }
            case .luggage, .folders:
                drawBag(&context, folder: scene == .folders)
            case .settings:
                context.draw(Text(Image(systemName: "gearshape.fill")).font(.system(size: 54)).foregroundStyle(Theme.marigold),
                             at: CGPoint(x: 45, y: 59))
            }
        } else {
            drawSky(&context, left: index == 0)
        }
    }

    private func drawSky(_ context: inout GraphicsContext, left: Bool) {
        let sky = Color(nsColor: NSColor(hex: 0x489CE6))
        context.fill(Path(CGRect(x: 0, y: 0, width: 90, height: 128)), with: .color(sky))
        if !left {
            context.fill(Path(ellipseIn: CGRect(x: 31, y: 21, width: 43, height: 43)), with: .color(Theme.marigold))
        }
        func cloud(_ x: CGFloat, _ y: CGFloat, _ color: Color) {
            for (offset, diameter): (CGFloat, CGFloat) in [(-25, 51), (13, 68), (66, 44), (95, 58)] {
                context.fill(Path(ellipseIn: CGRect(x: x + offset, y: y - diameter / 2,
                                                    width: diameter, height: diameter)), with: .color(color))
            }
            context.fill(Path(CGRect(x: x - 25, y: y, width: 178, height: 100)), with: .color(color))
        }
        cloud(left ? -28 : 12, left ? 95 : 86, Theme.sky)
        cloud(left ? 15 : -36, left ? 108 : 111, .white)
        if left && scene == .roomy {
            // Even the passenger's socks have a window seat.
            for x: CGFloat in [17, 50] {
                var foot = context
                foot.translateBy(x: x, y: x == 17 ? 54 : 65)
                foot.rotate(by: .degrees(17))
                foot.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: 24, height: 85), cornerRadius: 12),
                          with: .color(Theme.cream))
                for y: CGFloat in [18, 26] {
                    foot.fill(Path(CGRect(x: 0, y: y, width: 24, height: 4)), with: .color(Theme.peach))
                }
                foot.fill(Path(CGRect(x: -2, y: 37, width: 28, height: 60)), with: .color(Theme.ink))
            }
        }
    }

    private func drawBag(_ context: inout GraphicsContext, folder: Bool) {
        context.translateBy(x: 45, y: 66)
        context.rotate(by: .degrees(folder ? -12 : 10))
        func box(_ color: Color, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
            context.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(color))
        }
        if folder {
            box(Theme.marigold, -35, -30, 33, 24, 6)
            box(Theme.marigold, -35, -22, 70, 55, 7)
            box(.white, -30, -16, 60, 32, 4)
            box(Theme.peach, -35, -8, 70, 41, 7)
            box(Theme.ink, -26, 1, 20, 5, 2)
        } else {
            box(Theme.ink, -16, -44, 32, 22, 7)
            box(Theme.pine, -10, -38, 20, 17, 2)
            box(Theme.marigold, -32, -31, 64, 68, 10)
            box(Theme.ink, -33, -4, 66, 14, 3)
            box(Theme.cream, -12, -7, 24, 20, 4)
            box(Theme.ink, -7, -2, 14, 10, 2)
        }
    }
}
