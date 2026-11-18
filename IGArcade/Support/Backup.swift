import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Everything IG Arcade needs to restore a library: games (with images) and settings.
struct BackupFile: Codable {
    struct GameRecord: Codable {
        var uuid: UUID
        var name: String
        var shortcutName: String
        var bundleID: String
        var urlScheme: String
        var cover: Data?
        var backdrop: Data?
        var createdAt: Date
        var lastPlayed: Date?
        var playCount: Int
        // Added in 1.2; optional so older backups still import.
        var isFavorite: Bool?
        var platform: String?
        var appStoreID: Int?
        var screenshotURLs: [String]?
        var developer: String?
        var genre: String?
        var appDescription: String?
        var rating: Double?
        var ratingCount: Int?
        var ageRating: String?
        var previewVideoURL: String?
        var sortOrder: Int?
    }

    var app = "IG Arcade"
    var version = 2
    var exportedAt: Date
    var settings: [String: String]
    var games: [GameRecord]
}

enum BackupService {
    static let settingKeys = AppSettings.backupKeys

    static func export(games: [Game]) throws -> Data {
        let defaults = UserDefaults.standard
        var settings: [String: String] = [:]
        for key in settingKeys {
            if let value = defaults.object(forKey: key) {
                settings[key] = "\(value)"
            }
        }
        let records = games.map { game in
            BackupFile.GameRecord(uuid: game.uuid, name: game.name, shortcutName: game.shortcutName,
                                  bundleID: game.bundleID, urlScheme: game.urlScheme,
                                  cover: game.coverData, backdrop: game.backdropData,
                                  createdAt: game.createdAt, lastPlayed: game.lastPlayed, playCount: game.playCount,
                                  isFavorite: game.isFavorite, platform: game.platform, appStoreID: game.appStoreID,
                                  screenshotURLs: game.screenshotURLs, developer: game.developer, genre: game.genre,
                                  appDescription: game.appDescription, rating: game.rating, ratingCount: game.ratingCount,
                                  ageRating: game.ageRating, previewVideoURL: game.previewVideoURL,
                                  sortOrder: game.sortOrder)
        }
        let file = BackupFile(exportedAt: .now, settings: settings, games: records)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(file)
    }

    static func decode(_ data: Data) throws -> BackupFile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(BackupFile.self, from: data)
    }

    /// Adds or updates games by ID. With `replace`, the current library is removed first.
    static func restore(_ backup: BackupFile, replace: Bool, existing: [Game], context: ModelContext) {
        if replace {
            existing.forEach { context.delete($0) }
        }
        var current: [UUID: Game] = [:]
        if !replace {
            for game in existing where current[game.uuid] == nil {
                current[game.uuid] = game
            }
        }

        for record in backup.games {
            let game: Game
            if let match = current[record.uuid] {
                game = match
            } else {
                game = Game(name: record.name)
                game.uuid = record.uuid
                context.insert(game)
            }
            game.name = record.name
            game.shortcutName = record.shortcutName
            game.bundleID = record.bundleID
            game.urlScheme = record.urlScheme
            game.coverData = record.cover
            game.backdropData = record.backdrop
            game.createdAt = record.createdAt
            game.lastPlayed = record.lastPlayed
            game.playCount = record.playCount
            game.isFavorite = record.isFavorite ?? game.isFavorite
            game.platform = record.platform ?? game.platform
            game.appStoreID = record.appStoreID ?? game.appStoreID
            game.screenshotURLs = record.screenshotURLs ?? game.screenshotURLs
            game.developer = record.developer ?? game.developer
            game.genre = record.genre ?? game.genre
            game.appDescription = record.appDescription ?? game.appDescription
            game.rating = record.rating ?? game.rating
            game.ratingCount = record.ratingCount ?? game.ratingCount
            game.ageRating = record.ageRating ?? game.ageRating
            game.previewVideoURL = record.previewVideoURL ?? game.previewVideoURL
            game.sortOrder = record.sortOrder ?? game.sortOrder
        }
        try? context.save()

        let defaults = UserDefaults.standard
        for (key, value) in backup.settings where settingKeys.contains(key) {
            switch value.lowercased() {
            case "true", "1": defaults.set(true, forKey: key)
            case "false", "0": defaults.set(false, forKey: key)
            default: defaults.set(value, forKey: key)
            }
        }
        GamePalette.invalidateAll()
    }

    static var defaultFilename: String {
        "IG Arcade Backup \(Date.now.formatted(.iso8601.year().month().day()))"
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        data = contents
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
