import SwiftUI
import SwiftData
import UIKit

enum BackgroundStyle: String, CaseIterable, Identifiable {
    case screenshot, ambience, neon
    var id: String { rawValue }

    var title: String {
        switch self {
        case .screenshot: return "Game screenshot"
        case .ambience: return "Colour ambience"
        case .neon: return "Neon grid"
        }
    }

    var subtitle: String {
        switch self {
        case .screenshot: return "Sharp in-game image with a slow zoom"
        case .ambience: return "Soft moving colours from the cover"
        case .neon: return "Animated retro grid in the game's colour"
        }
    }

    var icon: String {
        switch self {
        case .screenshot: return "photo.fill"
        case .ambience: return "circle.hexagongrid.fill"
        case .neon: return "sun.horizon.fill"
        }
    }
}

/// Full-screen background: chosen style, optional video preview on top, optional particles.
struct ArcadeBackground: View {
    let game: Game?
    let style: BackgroundStyle
    var previews: Bool = false
    var effects: Bool = false
    var intensity: Double = 1
    var previewToken: Int = 0
    /// false plays the video once (trailer on the detail screen).
    var loopVideo: Bool = true
    var effectStyle: EffectStyle = .particles
    /// Effect in the selected cover's colours (true) or the effect's own colours (false).
    var effectCoverColors: Bool = true
    /// Colours for the effect instead of the cover's (a folder's colour).
    var effectColors: [Color]? = nil
    /// Freezes the effect (trailer playing, Low Power Mode) without removing it.
    var effectsPaused: Bool = false

    var body: some View {
        let colors = GamePalette.colors(for: game)

        ZStack {
            Theme.backgroundBottom

            switch style {
            case .screenshot:
                if let image = game?.backdropImage {
                    KenBurnsImage(image: image, intensity: intensity)
                        .id(game?.persistentModelID)
                        .transition(.opacity)
                } else {
                    AmbienceView(colors: colors, intensity: intensity)
                }
            case .ambience:
                AmbienceView(colors: colors, intensity: intensity)
            case .neon:
                NeonGridView(colors: colors, intensity: intensity)
            }

            if previews, let game {
                VideoPreviewLayer(game: game, token: previewToken, loop: loopVideo)
            }

            if effects && intensity > 0 {
                AmbientParticles(colors: effectColors ?? colors, intensity: intensity, style: effectStyle,
                                 useCoverColors: effectColors != nil || effectCoverColors,
                                 paused: effectsPaused)
                    .animation(.easeInOut(duration: 0.6), value: game?.persistentModelID)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.5), value: game?.persistentModelID)
    }
}

// MARK: - Game screenshot

struct KenBurnsImage: View {
    let image: UIImage
    var intensity: Double = 1
    @State private var zoomed = false

    var body: some View {
        Color.clear
            .overlay {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(zoomed ? 1.04 + 0.14 * intensity : 1.04, anchor: UnitPoint(x: 0.6, y: 0.4))
            }
            .clipped()
            .overlay {
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.92), location: 0),
                    .init(color: .black.opacity(0.55), location: 0.32),
                    .init(color: .clear, location: 0.62),
                ], startPoint: .bottom, endPoint: .top)
            }
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 170)
            }
            .onAppear {
                guard intensity > 0 else { return }
                withAnimation(.easeInOut(duration: 22).repeatForever(autoreverses: true)) {
                    zoomed = true
                }
            }
    }
}

// MARK: - Colour ambience

struct AmbienceView: View {
    let colors: [Color]
    var intensity: Double = 1

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: intensity == 0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate * intensity
            GeometryReader { geo in
                let size = max(geo.size.width, geo.size.height)
                ZStack {
                    Color(red: 0.04, green: 0.03, blue: 0.11)
                    blob(colors[safe: 0] ?? Theme.accent, size: size, in: geo.size,
                         x: 0.22 + 0.14 * sin(t / 8), y: 0.30 + 0.10 * cos(t / 9))
                    blob(colors[safe: 1] ?? Theme.accentAlt, size: size, in: geo.size,
                         x: 0.80 + 0.12 * cos(t / 10), y: 0.38 + 0.12 * sin(t / 7))
                    blob(colors[safe: 2] ?? Theme.accent, size: size * 0.85, in: geo.size,
                         x: 0.50 + 0.16 * sin(t / 11), y: 0.92 + 0.08 * cos(t / 8))
                }
                .drawingGroup()
            }
        }
        .overlay {
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
        }
    }

    private func blob(_ color: Color, size: CGFloat, in area: CGSize, x: Double, y: Double) -> some View {
        Circle()
            .fill(color)
            .frame(width: size * 0.75, height: size * 0.75)
            .position(x: area.width * x, y: area.height * y)
            .blur(radius: size * 0.09)
            .opacity(0.85)
    }
}

// MARK: - Neon grid

struct NeonGridView: View {
    let colors: [Color]
    var intensity: Double = 1

    var body: some View {
        let accent = colors[safe: 0] ?? Theme.accent
        let accent2 = colors[safe: 1] ?? Theme.accentAlt
        let night = Color(red: 0.02, green: 0.01, blue: 0.10)

        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: intensity == 0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate * intensity
            Canvas { context, size in
                let w = size.width, h = size.height
                let horizon = h * 0.56, cx = w / 2

                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(night))
                context.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon)),
                             with: .linearGradient(Gradient(colors: [night, accent2.opacity(0.35)]),
                                                   startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))

                for i in 0..<90 {
                    let twinkle = 0.3 + 0.7 * abs(sin(t * 0.7 + Double(i)))
                    let s: CGFloat = random(i + 7) > 0.85 ? 2.2 : 1.3
                    let rect = CGRect(x: random(i) * w, y: random(i + 99) * horizon * 0.85, width: s, height: s)
                    context.fill(Path(rect), with: .color(.white.opacity(twinkle)))
                }

                let r = h * 0.27
                let sun = Path(ellipseIn: CGRect(x: cx - r, y: horizon - r, width: r * 2, height: r * 2))
                context.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: horizon)))
                    layer.addFilter(.shadow(color: accent, radius: 30))
                    layer.fill(sun, with: .linearGradient(Gradient(colors: [accent2, accent]),
                                                          startPoint: CGPoint(x: cx, y: horizon - r),
                                                          endPoint: CGPoint(x: cx, y: horizon)))
                }
                context.drawLayer { layer in
                    layer.clip(to: sun)
                    for k in 0..<6 {
                        let y = horizon - r * 0.05 - CGFloat(k) * r * 0.13
                        let thickness = CGFloat(6 - k) * 1.6
                        layer.fill(Path(CGRect(x: cx - r, y: y - thickness, width: r * 2, height: thickness)),
                                   with: .color(night))
                    }
                }

                context.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)),
                             with: .color(Color(red: 0.03, green: 0.02, blue: 0.11)))

                context.drawLayer { layer in
                    layer.addFilter(.shadow(color: accent, radius: 6))
                    var verticals = Path()
                    for i in -16...16 {
                        verticals.move(to: CGPoint(x: cx + CGFloat(i) * w * 0.012, y: horizon))
                        verticals.addLine(to: CGPoint(x: cx + CGFloat(i) * w * 0.12, y: h))
                    }
                    layer.stroke(verticals, with: .color(accent.opacity(0.75)), lineWidth: 1.5)

                    let offset = (t * 0.22).truncatingRemainder(dividingBy: 1)
                    for i in 0..<14 {
                        let z = (Double(i) + offset) / 14
                        let y = horizon + (h - horizon) * CGFloat(z * z)
                        var line = Path()
                        line.move(to: CGPoint(x: 0, y: y))
                        line.addLine(to: CGPoint(x: w, y: y))
                        layer.stroke(line, with: .color(accent.opacity(0.15 + 0.85 * z)), lineWidth: 1.5)
                    }

                    var horizonLine = Path()
                    horizonLine.move(to: CGPoint(x: 0, y: horizon))
                    horizonLine.addLine(to: CGPoint(x: w, y: horizon))
                    layer.stroke(horizonLine, with: .color(accent), lineWidth: 2.5)
                }
            }
        }
        .overlay {
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
        }
    }

    private func random(_ i: Int) -> CGFloat {
        let x = sin(Double(i) * 127.1) * 43758.5453
        return CGFloat(x - floor(x))
    }
}

// MARK: - Ambient effects

/// Moving effect over the background: light particles, snow, twinkling stars, embers or rain.
struct AmbientParticles: View {
    let colors: [Color]
    let intensity: Double
    var style: EffectStyle = .particles
    var useCoverColors: Bool = true
    var paused: Bool = false

    /// Colours used for this frame: the cover's, or the effect's own.
    private var palette: [Color] {
        if useCoverColors { return colors }
        switch style {
        case .embers: return emberColors
        case .snow: return [.white]
        case .rain: return [Color(white: 0.9), Color(red: 0.72, green: 0.84, blue: 1)]
        case .particles, .stars: return [.white, Color(white: 0.85), Color(red: 0.8, green: 0.9, blue: 1)]
        }
    }

    private let emberColors: [Color] = [Color(red: 1, green: 0.55, blue: 0.15), Color(red: 1, green: 0.3, blue: 0.1),
                                        Color(red: 1, green: 0.8, blue: 0.3)]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                guard !colors.isEmpty else { return }
                switch style {
                case .particles: drawParticles(&context, size, t)
                case .snow: drawSnow(&context, size, t)
                case .stars: drawStars(&context, size, t)
                case .embers: drawEmbers(&context, size, t)
                case .rain: drawRain(&context, size, t)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func glow(_ context: inout GraphicsContext, x: Double, y: Double, r: Double, color: Color, alpha: Double) {
        let rect = CGRect(x: x - r * 3, y: y - r * 3, width: r * 6, height: r * 6)
        context.fill(Path(ellipseIn: rect),
                     with: .radialGradient(Gradient(colors: [color.opacity(alpha), color.opacity(0)]),
                                           center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r * 3))
        context.fill(Path(ellipseIn: CGRect(x: x - r * 0.5, y: y - r * 0.5, width: r, height: r)),
                     with: .color(.white.opacity(alpha)))
    }

    private func drawParticles(_ context: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let count = Int(16 + 34 * intensity)
        for i in 0..<count {
            let speed = (0.012 + 0.03 * random(i * 3 + 1)) * intensity
            let progress = (random(i * 3 + 2) + t * speed).truncatingRemainder(dividingBy: 1)
            let x = (random(i * 3) + 0.03 * sin(t * 0.4 + Double(i))) * size.width
            let y = size.height * (1 - progress)
            let r = 1.2 + 3.2 * random(i * 7 + 5)
            let alpha = (0.15 + 0.5 * sin(.pi * progress)) * (0.5 + 0.5 * intensity)
            glow(&context, x: x, y: y, r: r, color: palette[i % palette.count], alpha: alpha)
        }
    }

    private func drawSnow(_ context: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let count = Int(30 + 50 * intensity)
        for i in 0..<count {
            let speed = (0.02 + 0.04 * random(i * 5 + 1)) * max(intensity, 0.3)
            let progress = (random(i * 5 + 2) + t * speed).truncatingRemainder(dividingBy: 1)
            let x = (random(i * 5) + 0.04 * sin(t * 0.6 + Double(i) * 1.7)) * size.width
            let y = size.height * progress
            let r = 1.2 + 2.6 * random(i * 5 + 3)
            let flake = useCoverColors ? palette[i % palette.count] : Color.white
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color(flake.opacity(0.35 + 0.45 * random(i * 5 + 4))))
        }
    }

    private func drawStars(_ context: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let count = Int(40 + 50 * intensity)
        for i in 0..<count {
            let x = random(i * 2) * size.width
            let y = random(i * 2 + 1) * size.height * 0.85
            let twinkle = 0.15 + 0.85 * abs(sin(t * (0.4 + random(i) * 1.2) * max(intensity, 0.3) + Double(i)))
            let r = 0.8 + 1.8 * random(i * 3 + 7)
            glow(&context, x: x, y: y, r: r, color: palette[i % palette.count], alpha: twinkle * 0.8)
        }
    }

    private func drawEmbers(_ context: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let count = Int(20 + 40 * intensity)
        for i in 0..<count {
            let speed = (0.04 + 0.06 * random(i * 3 + 1)) * max(intensity, 0.3)
            let progress = (random(i * 3 + 2) + t * speed).truncatingRemainder(dividingBy: 1)
            let x = (random(i * 3) + 0.05 * sin(t * 1.3 + Double(i))) * size.width
            let y = size.height * (1 - progress)
            let flicker = 0.6 + 0.4 * sin(t * 9 + Double(i) * 3)
            let r = 1 + 2.2 * random(i * 7 + 5)
            glow(&context, x: x, y: y, r: r, color: palette[i % palette.count],
                 alpha: (1 - progress) * 0.8 * flicker)
        }
    }

    /// Soft, slightly slanted rain with a few ripples near the bottom. Thin and dim, to stay calm.
    private func drawRain(_ context: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let count = Int(30 + 50 * intensity)
        let wind = 0.12
        for i in 0..<count {
            let depth = random(i * 4 + 3)
            let speed = (0.3 + 0.28 * depth) * max(intensity, 0.4)
            let progress = (random(i * 4 + 1) + t * speed).truncatingRemainder(dividingBy: 1)
            let length = 12 + 26 * depth
            let y = progress * (size.height + length) - length
            let base = random(i * 4) * (size.width + size.height * wind) - size.height * wind
            let x = base + y * wind
            let top = CGPoint(x: x, y: y)
            let bottom = CGPoint(x: x + length * wind, y: y + length)
            var path = Path()
            path.move(to: top)
            path.addLine(to: bottom)
            let color = palette[i % palette.count]
            // Cover colours need a bit more strength than white to show.
            let alpha = useCoverColors ? 0.2 + 0.35 * depth : 0.1 + 0.2 * depth
            context.stroke(path,
                           with: .linearGradient(Gradient(colors: [color.opacity(0), color.opacity(alpha)]),
                                                 startPoint: top, endPoint: bottom),
                           style: StrokeStyle(lineWidth: (useCoverColors ? 0.8 : 0.6) + 1.0 * depth, lineCap: .round))
        }
        let ripples = Int(3 + 5 * intensity)
        for i in 0..<ripples {
            let cycle = 1.8 + random(i * 9 + 2)
            let phase = t / cycle + random(i * 9 + 1)
            let k = phase - floor(phase)
            let n = Int(floor(phase).truncatingRemainder(dividingBy: 997))
            let x = random(i * 31 + n * 7) * size.width
            let y = size.height * (0.8 + 0.17 * random(i * 17 + n * 3))
            let r = 4 + 16 * k
            context.stroke(Path(ellipseIn: CGRect(x: x - r, y: y - r * 0.3, width: r * 2, height: r * 0.6)),
                           with: .color(palette[i % palette.count].opacity((useCoverColors ? 0.35 : 0.22) * (1 - k))), lineWidth: 0.8)
        }
    }

    private func random(_ i: Int) -> Double {
        let x = sin(Double(i) * 78.233) * 43758.5453
        return x - floor(x)
    }
}

// MARK: - Colours from the cover

/// Picks three vivid colours from a game's cover (cached per game).
enum GamePalette {
    private static var cache: [UUID: [UIColor]] = [:]

    private static let fallbacks: [[UIColor]] = [
        [UIColor(red: 0.36, green: 0.20, blue: 0.95, alpha: 1), UIColor(red: 0.00, green: 0.75, blue: 1.00, alpha: 1), UIColor(red: 0.80, green: 0.25, blue: 0.85, alpha: 1)],
        [UIColor(red: 0.00, green: 0.65, blue: 0.90, alpha: 1), UIColor(red: 0.20, green: 0.30, blue: 0.95, alpha: 1), UIColor(red: 0.10, green: 0.85, blue: 0.75, alpha: 1)],
        [UIColor(red: 0.95, green: 0.20, blue: 0.55, alpha: 1), UIColor(red: 0.45, green: 0.25, blue: 0.95, alpha: 1), UIColor(red: 1.00, green: 0.55, blue: 0.20, alpha: 1)],
        [UIColor(red: 0.10, green: 0.80, blue: 0.55, alpha: 1), UIColor(red: 0.10, green: 0.50, blue: 0.90, alpha: 1), UIColor(red: 0.60, green: 0.90, blue: 0.20, alpha: 1)],
        [UIColor(red: 1.00, green: 0.55, blue: 0.15, alpha: 1), UIColor(red: 0.90, green: 0.20, blue: 0.25, alpha: 1), UIColor(red: 1.00, green: 0.80, blue: 0.20, alpha: 1)],
    ]

    /// Vivid colours, brightened so they glow on the dark background.
    static func colors(for game: Game?) -> [Color] {
        uiColors(for: game).map { color in
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return Color(hue: Double(h), saturation: Double(max(s, 0.55)), brightness: Double(max(b, 0.9)))
        }
    }

    /// Deep version of the artwork's main colour, so white text on it stays readable.
    static func buttonColor(for game: Game?) -> Color {
        guard let color = uiColors(for: game).first else { return Theme.accent }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: Double(max(s, 0.65)), brightness: 0.6)
    }

    static func invalidate(_ game: Game) {
        cache[game.uuid] = nil
    }

    static func invalidateAll() {
        cache.removeAll()
    }

    private static func uiColors(for game: Game?) -> [UIColor] {
        guard let game else { return fallbacks[0] }
        if let cached = cache[game.uuid] { return cached }

        let sum = game.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        var result = fallbacks[sum % fallbacks.count]
        if let image = game.coverImage, let extracted = extract(from: image) {
            result = extracted
        }
        cache[game.uuid] = result
        return result
    }

    private static func extract(from uiImage: UIImage) -> [UIColor]? {
        guard let image = uiImage.cgImage else { return nil }
        let side = 8
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let raw = context.data else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let pixels = raw.bindMemory(to: UInt8.self, capacity: side * side * 4)

        var candidates: [(color: UIColor, hue: CGFloat, score: CGFloat)] = []
        for i in 0..<(side * side) {
            let r = CGFloat(pixels[i * 4]) / 255
            let g = CGFloat(pixels[i * 4 + 1]) / 255
            let b = CGFloat(pixels[i * 4 + 2]) / 255
            let color = UIColor(red: r, green: g, blue: b, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            color.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            guard v > 0.15 else { continue }
            candidates.append((color, h, s * 0.7 + v * 0.3))
        }
        candidates.sort { $0.score > $1.score }

        var picked: [(color: UIColor, hue: CGFloat)] = []
        for candidate in candidates where picked.count < 3 {
            let distinct = picked.allSatisfy { other in
                let diff = abs(other.hue - candidate.hue)
                return min(diff, 1 - diff) > 0.07
            }
            if distinct { picked.append((candidate.color, candidate.hue)) }
        }
        guard let first = picked.first else { return nil }
        while picked.count < 3 {
            picked.append((first.color, first.hue))
        }
        return picked.map(\.color)
    }
}
