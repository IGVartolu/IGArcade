import Foundation
import SwiftData
import SwiftUI

/// A folder you make, like "Halo" or "Racing". A game can be in several folders
/// (Game.folderIDs holds the folders' IDs).
@Model
final class GameFolder {
    var uuid: UUID = UUID()
    var name: String = ""
    var icon: String = "folder.fill"
    var colorHex: String = "#7C6BFF"
    var sortOrder: Int = 0
    var createdAt: Date = Date()
    /// Background effect while this folder is selected: "" = same as Settings, "none" = off,
    /// otherwise an EffectStyle raw value.
    var effectRaw: String = ""
    /// Draw the effect in the folder's colour instead of the cover's.
    var effectInFolderColor: Bool = false

    init(name: String, icon: String = "folder.fill", colorHex: String = "#7C6BFF") {
        self.uuid = UUID()
        self.name = name
        self.icon = icon
        self.colorHex = colorHex
        self.createdAt = Date()
        self.sortOrder = Int(Date().timeIntervalSince1970)
    }

    var id: String { uuid.uuidString }
    var color: Color { Color(hex: colorHex) ?? Theme.accent }
}

/// Your own logo image for a platform, replacing the built-in badge.
@Model
final class PlatformLogo {
    /// Lowercased platform name, e.g. "xbox 360".
    var key: String = ""
    @Attribute(.externalStorage) var imageData: Data?

    init(key: String, imageData: Data?) {
        self.key = key
        self.imageData = imageData
    }
}

/// What the filter bar on the home screen shows.
enum LibraryFilter: Hashable {
    case all
    case folder(String)
    case platform(String)
}

enum FolderStyle {
    static let icons = [
        "folder.fill", "star.fill", "flame.fill", "bolt.fill", "car.fill", "flag.checkered",
        "shield.fill", "scope", "trophy.fill", "gamecontroller.fill", "person.2.fill", "heart.fill",
        "leaf.fill", "moon.stars.fill", "sparkles", "cloud.fill", "puzzlepiece.fill", "figure.run",
    ]
    static let colors = ["#7C6BFF", "#2FD6FF", "#30D158", "#FFD60A", "#FF9F0A", "#FF453A", "#FF375F", "#BF5AF2", "#8E8E93"]
}

extension Color {
    /// "#RRGGBB" → Color.
    init?(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let number = UInt32(value, radix: 16) else { return nil }
        self.init(red: Double((number >> 16) & 0xFF) / 255,
                  green: Double((number >> 8) & 0xFF) / 255,
                  blue: Double(number & 0xFF) / 255)
    }
}
