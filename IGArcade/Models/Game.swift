import Foundation
import SwiftData
import UIKit

@Model
final class Game {
    var uuid: UUID = UUID()
    var name: String = ""
    /// Exact name of the iOS Shortcut that opens this game (fallback launch method).
    var shortcutName: String = ""
    /// App bundle ID, e.g. com.mojang.minecraftpe (direct launch).
    var bundleID: String = ""
    /// URL scheme, e.g. minecraft:// (second launch method).
    var urlScheme: String = ""
    @Attribute(.externalStorage) var coverData: Data?
    /// Landscape in-game image used by the "Game screenshot" background.
    @Attribute(.externalStorage) var backdropData: Data?
    var createdAt: Date = Date()
    var lastPlayed: Date?
    var playCount: Int = 0

    init(name: String,
         shortcutName: String = "",
         bundleID: String = "",
         urlScheme: String = "",
         coverData: Data? = nil,
         backdropData: Data? = nil) {
        self.uuid = UUID()
        self.name = name
        self.shortcutName = shortcutName
        self.bundleID = bundleID
        self.urlScheme = urlScheme
        self.coverData = coverData
        self.backdropData = backdropData
        self.createdAt = Date()
    }

    var coverImage: UIImage? {
        guard let coverData else { return nil }
        return UIImage(data: coverData)
    }

    var backdropImage: UIImage? {
        guard let backdropData else { return nil }
        return UIImage(data: backdropData)
    }

    /// shortcuts://run-shortcut?name=<name> runs the shortcut, which opens the game.
    var launchURL: URL? {
        Game.shortcutURL(for: shortcutName)
    }

    var hasLaunchMethod: Bool {
        !bundleID.trimmed.isEmpty || !urlScheme.trimmed.isEmpty || !shortcutName.trimmed.isEmpty
    }

    /// "Played 3 times · 2 hours ago" or "Never played".
    var playSummary: String {
        guard let lastPlayed else { return "Never played" }
        let times = playCount == 1 ? "1 time" : "\(playCount) times"
        return "Played \(times) · \(lastPlayed.formatted(.relative(presentation: .named)))"
    }

    static func shortcutURL(for shortcutName: String) -> URL? {
        let trimmed = shortcutName.trimmed
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        else { return nil }
        return URL(string: "shortcuts://run-shortcut?name=\(encoded)")
    }

    /// Accepts "minecraft", "minecraft:" or "minecraft://".
    static func schemeURL(for scheme: String) -> URL? {
        var value = scheme.trimmed
        guard !value.isEmpty else { return nil }
        if !value.contains(":") { value += "://" }
        guard let url = URL(string: value), url.scheme != nil else { return nil }
        return url
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
