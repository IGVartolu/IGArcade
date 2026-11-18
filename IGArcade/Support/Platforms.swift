import SwiftUI
import UIKit

/// Platform names, colours, icons and short labels for badges.
/// Built-in badges use generic icons and colours, not the brands' logos; you can add your own logo per platform.
enum Platforms {
    static let suggestions = [
        "iOS", "Cloud",
        "Xbox 360", "Xbox One", "Xbox Series X|S", "Xbox",
        "PlayStation", "PlayStation 2", "PlayStation 3", "PSP", "PS Vita",
        "Nintendo Switch", "Nintendo 3DS", "Nintendo DS", "Wii", "Wii U", "GameCube", "Nintendo 64",
        "SNES", "NES", "Game Boy", "Game Boy Color", "Game Boy Advance",
        "Sega Genesis", "Dreamcast", "PC", "Web",
    ]

    struct Style {
        let color: Color
        let symbol: String
        let short: String
    }

    static func key(_ name: String) -> String {
        name.trimmed.lowercased()
    }

    static func style(for name: String) -> Style {
        let n = key(name)
        let short = shortName(n, original: name.trimmed)
        let xbox = Color(red: 0.06, green: 0.49, blue: 0.06)
        let playstation = Color(red: 0.0, green: 0.30, blue: 0.75)
        let nintendo = Color(red: 0.88, green: 0.0, blue: 0.08)

        if n.contains("xbox") { return Style(color: xbox, symbol: "logo.xbox", short: short) }
        if n.contains("playstation") || n.hasPrefix("ps") { return Style(color: playstation, symbol: "logo.playstation", short: short) }
        if ["nintendo", "switch", "wii", "gamecube", "game boy", "nes", "snes", "3ds"].contains(where: { n.contains($0) }) || n == "ds" {
            return Style(color: nintendo, symbol: "gamecontroller.fill", short: short)
        }
        if n.contains("sega") || n.contains("genesis") || n.contains("dreamcast") {
            return Style(color: Color(red: 0.05, green: 0.35, blue: 0.85), symbol: "gamecontroller.fill", short: short)
        }
        if n == "ios" || n.contains("iphone") || n.contains("ipad") { return Style(color: Color(white: 0.35), symbol: "ipad.landscape", short: short) }
        if n.contains("cloud") { return Style(color: Color(red: 0.0, green: 0.55, blue: 0.65), symbol: "cloud.fill", short: short) }
        if n == "pc" || n.contains("windows") { return Style(color: Color(red: 0.2, green: 0.25, blue: 0.4), symbol: "desktopcomputer", short: short) }
        if n == "web" { return Style(color: Color(red: 0.3, green: 0.3, blue: 0.55), symbol: "globe", short: short) }
        return Style(color: Theme.accent, symbol: "gamecontroller.fill", short: short)
    }

    private static func shortName(_ n: String, original: String) -> String {
        let known: [String: String] = [
            "xbox 360": "X360", "xbox one": "XB1", "xbox series x|s": "XSX", "xbox series x": "XSX",
            "playstation": "PS1", "playstation 2": "PS2", "playstation 3": "PS3", "playstation 4": "PS4",
            "playstation 5": "PS5", "ps vita": "Vita", "nintendo switch": "Switch", "nintendo 3ds": "3DS",
            "nintendo ds": "DS", "nintendo 64": "N64", "game boy advance": "GBA", "game boy color": "GBC",
            "game boy": "GB", "gamecube": "GC", "sega genesis": "Genesis",
        ]
        if let value = known[n] { return value }
        return original.count > 9 ? String(original.prefix(8)) + "…" : original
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

/// Small platform badge: your own logo if you added one, otherwise a coloured label.
struct PlatformBadge: View {
    let platform: String
    var large: Bool = false

    @Environment(\.platformLogos) private var logos

    var body: some View {
        let name = platform.trimmed
        if !name.isEmpty {
            if let logo = logos[Platforms.key(name)] {
                Image(uiImage: logo)
                    .resizable()
                    .scaledToFit()
                    .frame(height: large ? 26 : 16)
                    .padding(.horizontal, large ? 10 : 6)
                    .padding(.vertical, large ? 6 : 4)
                    .background(.black.opacity(0.55), in: Capsule())
                    .accessibilityLabel(name)
            } else {
                let style = Platforms.style(for: name)
                HStack(spacing: large ? 6 : 4) {
                    Image(systemName: style.symbol)
                    Text(style.short).lineLimit(1)
                }
                .font(large ? .subheadline.weight(.bold) : .caption2.weight(.heavy))
                .foregroundStyle(.white)
                .padding(.horizontal, large ? 10 : 6)
                .padding(.vertical, large ? 5 : 3)
                .background(style.color, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.25)))
                .accessibilityLabel(name)
            }
        }
    }
}
