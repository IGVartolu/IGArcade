import SwiftUI
import UIKit

/// Platform names, colours, icons and short labels for badges and chips.
/// Built-in badges use generic icons and colours, not the brands' logos; you can add your own logo per platform.
enum Platforms {
    static let suggestions = [
        "iOS", "Cloud",
        "Xbox 360", "Xbox One", "Xbox Series X|S", "Xbox",
        "PlayStation", "PlayStation 2", "PlayStation 3", "PSP", "PS Vita",
        "Nintendo Switch 2", "Nintendo Switch", "Nintendo 3DS", "Nintendo DS", "Wii", "Wii U", "GameCube", "Nintendo 64",
        "SNES", "NES", "Game Boy", "Game Boy Color", "Game Boy Advance",
        "Sega Genesis", "Dreamcast", "PC", "Web",
    ]

    struct Style {
        /// Deep colour, used to fill the active chip.
        let color: Color
        /// Light version of the same colour, for icons on dark glass.
        let light: Color
        let symbol: String
        let short: String
    }

    static func key(_ name: String) -> String {
        name.trimmed.lowercased()
    }

    /// Which filter chip a platform falls under. Xbox 360 games are shown under the Xbox chip.
    static func group(_ name: String) -> String {
        key(name) == "xbox 360" ? "Xbox" : name.trimmed
    }

    /// One family per brand, but every console its own shade and icon,
    /// so for example Xbox 360 and the original Xbox are easy to tell apart.
    static func style(for name: String) -> Style {
        let n = key(name)

        func make(_ h: Double, _ s: Double, _ b: Double, _ symbol: String, _ short: String) -> Style {
            Style(color: Color(hue: h, saturation: s, brightness: b),
                  light: Color(hue: h, saturation: min(s, 0.55), brightness: 1),
                  symbol: symbol, short: short)
        }

        switch n {
        // Xbox family: greens from bright to near-black
        case "xbox 360": return make(0.30, 0.6, 0.38, "logo.xbox", "360")
        case "xbox one": return make(0.33, 0.85, 0.45, "logo.xbox", "One")
        case "xbox series x|s", "xbox series x", "xbox series s", "xbox series": return make(0.36, 0.7, 0.3, "square.stack.3d.up.fill", "Series")
        case "xbox": return make(0.30, 0.55, 0.28, "logo.xbox", "Xbox")
        // PlayStation family: grey → deep blue → black
        case "playstation", "playstation 1", "ps1": return make(0.62, 0.12, 0.55, "logo.playstation", "PS1")
        case "playstation 2", "ps2": return make(0.62, 0.9, 0.5, "logo.playstation", "PS2")
        case "playstation 3", "ps3": return make(0.64, 0.35, 0.3, "logo.playstation", "PS3")
        case "playstation 4", "ps4": return make(0.6, 0.8, 0.55, "logo.playstation", "PS4")
        case "playstation 5", "ps5": return make(0.6, 0.15, 0.7, "logo.playstation", "PS5")
        case "psp": return make(0.58, 0.5, 0.45, "rectangle.landscape.rotate", "PSP")
        case "ps vita": return make(0.55, 0.7, 0.55, "rectangle.landscape.rotate", "Vita")
        // Nintendo family: reds, each console a different icon
        case "nintendo switch 2", "switch 2": return make(0.97, 0.9, 0.55, "switch.2", "Switch 2")
        case "nintendo switch", "switch": return make(0.99, 0.85, 0.75, "switch.2", "Switch")
        case "nintendo 3ds", "3ds": return make(0.0, 0.75, 0.6, "rectangle.split.1x2.fill", "3DS")
        case "nintendo ds", "ds": return make(0.0, 0.25, 0.6, "rectangle.split.1x2", "DS")
        case "wii": return make(0.58, 0.08, 0.75, "dot.radiowaves.left.and.right", "Wii")
        case "wii u": return make(0.55, 0.6, 0.65, "ipad.landscape", "Wii U")
        case "gamecube": return make(0.75, 0.55, 0.5, "cube.fill", "GC")
        case "nintendo 64", "n64": return make(0.02, 0.7, 0.5, "gamecontroller.fill", "N64")
        case "snes", "super nintendo": return make(0.75, 0.3, 0.55, "gamecontroller", "SNES")
        case "nes": return make(0.0, 0.0, 0.45, "gamecontroller", "NES")
        case "game boy", "gb": return make(0.2, 0.3, 0.5, "rectangle.portrait.fill", "GB")
        case "game boy color", "gbc": return make(0.85, 0.55, 0.6, "rectangle.portrait.fill", "GBC")
        case "game boy advance", "gba": return make(0.72, 0.6, 0.55, "rectangle.landscape.rotate", "GBA")
        // Others
        case "sega genesis", "genesis", "mega drive": return make(0.6, 0.0, 0.25, "gamecontroller.fill", "Genesis")
        case "dreamcast": return make(0.08, 0.8, 0.8, "hurricane", "DC")
        case "ios", "iphone", "ipad": return make(0.6, 0.05, 0.5, "ipad.landscape", "iOS")
        case "cloud": return make(0.52, 0.7, 0.55, "cloud.fill", "Cloud")
        case "pc", "windows": return make(0.6, 0.35, 0.35, "desktopcomputer", "PC")
        case "web": return make(0.7, 0.3, 0.45, "globe", "Web")
        default: break
        }

        // Unknown names: a calm colour from the brand family if recognisable, else the accent.
        let original = name.trimmed
        let short = original.count > 9 ? String(original.prefix(8)) + "…" : original
        if n.contains("xbox") { return make(0.33, 0.7, 0.4, "logo.xbox", short) }
        if n.contains("playstation") || n.hasPrefix("ps") { return make(0.62, 0.7, 0.45, "logo.playstation", short) }
        if n.contains("nintendo") || n.contains("game boy") { return make(0.0, 0.7, 0.55, "gamecontroller.fill", short) }
        return make(0.72, 0.4, 0.5, "gamecontroller.fill", short)
    }
}

private struct PlatformLogosKey: EnvironmentKey {
    static let defaultValue: [String: UIImage] = [:]
}

extension EnvironmentValues {
    /// Your own platform logos, keyed by Platforms.key(name).
    var platformLogos: [String: UIImage] {
        get { self[PlatformLogosKey.self] }
        set { self[PlatformLogosKey.self] = newValue }
    }
}

/// Platform badge on covers and in Settings: dark glass with a coloured icon,
/// or your own logo if you added one.
struct PlatformBadge: View {
    let platform: String
    var large: Bool = false
    /// Only the platform's icon (small covers), so less of the artwork is hidden.
    var iconOnly: Bool = false

    @Environment(\.platformLogos) private var logos

    var body: some View {
        let name = platform.trimmed
        if !name.isEmpty {
            Group {
                if let logo = logos[Platforms.key(name)] {
                    Image(uiImage: logo)
                        .resizable()
                        .scaledToFit()
                        .frame(height: large ? 22 : (iconOnly ? 11 : 14))
                } else if iconOnly {
                    let style = Platforms.style(for: name)
                    Image(systemName: style.symbol)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(style.light)
                } else {
                    let style = Platforms.style(for: name)
                    HStack(spacing: large ? 6 : 4) {
                        Image(systemName: style.symbol)
                            .foregroundStyle(style.light)
                        Text(style.short)
                            .lineLimit(1)
                            .foregroundStyle(.white)
                    }
                    .font(large ? .subheadline.weight(.bold) : .caption2.weight(.heavy))
                }
            }
            .padding(.horizontal, large ? 10 : (iconOnly ? 5 : 6))
            .padding(.vertical, large ? 5 : (iconOnly ? 4 : 3))
            .background(.black.opacity(0.55), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.18)))
            .accessibilityLabel(name)
        }
    }
}
