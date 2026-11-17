import Foundation
import SwiftData
import UIKit

@Model
final class Game {
    var uuid: UUID = UUID()
    var name: String = ""
    /// Exact name of the iOS Shortcut that opens this game.
    var shortcutName: String = ""
    @Attribute(.externalStorage) var coverData: Data?
    var createdAt: Date = Date()
    var lastPlayed: Date?
    var playCount: Int = 0

    init(name: String, shortcutName: String, coverData: Data? = nil) {
        self.uuid = UUID()
        self.name = name
        self.shortcutName = shortcutName
        self.coverData = coverData
        self.createdAt = Date()
    }

    var coverImage: UIImage? {
        guard let coverData else { return nil }
        return UIImage(data: coverData)
    }

    /// shortcuts://run-shortcut?name=<name> runs the shortcut, which opens the game.
    var launchURL: URL? {
        Game.shortcutURL(for: shortcutName)
    }

    /// "Played 3 times · 2 hours ago" or "Never played".
    var playSummary: String {
        guard let lastPlayed else { return "Never played" }
        let times = playCount == 1 ? "1 time" : "\(playCount) times"
        return "Played \(times) · \(lastPlayed.formatted(.relative(presentation: .named)))"
    }

    static func shortcutURL(for shortcutName: String) -> URL? {
        let trimmed = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        else { return nil }
        return URL(string: "shortcuts://run-shortcut?name=\(encoded)")
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
