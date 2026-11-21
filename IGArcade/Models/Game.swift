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
    /// Total play time in seconds (see PlaySession).
    var playSeconds: Double = 0

    var isFavorite: Bool = false
    /// Position in All Games; set by dragging. New games go to the end.
    var sortOrder: Int = 0
    /// IDs of the folders this game is in.
    var folderIDs: [String] = []
    /// Free text, e.g. "iOS", "Nintendo DS", "Cloud".
    var platform: String = ""

    // App Store details, filled by App Store search or lookup.
    var appStoreID: Int = 0
    var screenshotURLs: [String] = []
    var developer: String = ""
    var genre: String = ""
    var appDescription: String = ""
    var rating: Double = 0
    var ratingCount: Int = 0
    var ageRating: String = ""
    var publisher: String = ""
    var releaseDate: Date?
    /// Wikidata ID the game info came from (e.g. Q137802 for Halo 3).
    var wikidataID: String = ""

    /// Online trailer: a video link (App Store, Steam, Xbox, PlayStation, Internet Archive)
    /// or "youtube:<video ID>" for a YouTube trailer.
    var previewVideoURL: String = ""
    /// Theme song found online (a 30-second Apple Music or Deezer preview, or a link you pasted).
    /// "-" means a search found nothing, so it isn't searched again on every visit.
    var themeURL: String = ""
    /// Where the theme song came from ("Apple Music", "Deezer", "Link") and its title, for the editor.
    var themeTitle: String = ""
    /// File name of your own theme song (MP3/M4A), stored in the app's Themes folder.
    var localThemeName: String = ""
    /// Where the theme song starts, in seconds (Edit → Music).
    var themeStart: Double = 0
    /// Where it loops back, in seconds; 0 means the end of the song.
    var themeEnd: Double = 0
    /// This game's theme volume, on top of the volume in Settings (1 = 100%).
    var themeGain: Double = 1
    /// File name of a video the user added, stored in the app's Videos folder.
    var localVideoName: String = ""
    /// Last automatic media lookup, so it isn't repeated on every visit.
    var mediaCheckedAt: Date?
    /// Version of the trailer sources last tried (2 = Steam by exact ID, PlayStation, Internet Archive, YouTube).
    var trailerSourcesVersion: Int = 0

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
        // Larger than any dragged position (0, 1, 2…), so new games appear last.
        self.sortOrder = Int(Date().timeIntervalSince1970)
    }

    /// All Games order: your dragged order, then date added.
    static let librarySort = [SortDescriptor(\Game.sortOrder), SortDescriptor(\Game.createdAt)]

    /// Downsampled and cached; safe to call while scrolling.
    var coverImage: UIImage? {
        MediaStore.image(data: coverData, key: "\(uuid.uuidString)-cover", maxPixel: 1000)
    }

    var backdropImage: UIImage? {
        MediaStore.image(data: backdropData, key: "\(uuid.uuidString)-backdrop", maxPixel: 2560)
    }

    /// Own video first, then the online trailer. nil for YouTube trailers (they play in a web player).
    var videoURL: URL? {
        if let local = MediaStore.videoFileURL(named: localVideoName) { return local }
        let remote = previewVideoURL.trimmed
        guard !remote.isEmpty, !remote.hasPrefix("youtube:") else { return nil }
        return URL(string: remote)
    }

    /// YouTube trailer ID, when the trailer is a YouTube video and there's no own video.
    var youTubeID: String? {
        guard MediaStore.videoFileURL(named: localVideoName) == nil, previewVideoURL.hasPrefix("youtube:") else { return nil }
        let id = String(previewVideoURL.dropFirst(8))
        return id.isEmpty ? nil : id
    }

    var hasTrailer: Bool { videoURL != nil || youTubeID != nil }

    /// Your own theme song first, then the one found online.
    var themeSongURL: URL? {
        if let local = MediaStore.themeFileURL(named: localThemeName) { return local }
        let remote = themeURL.trimmed
        guard !remote.isEmpty, remote != "-" else { return nil }
        return URL(string: remote)
    }

    /// Copies App Store details. With `overwrite` false (automatic lookups), only empty fields
    /// are filled, so text and screenshots you added yourself are kept.
    func apply(_ app: AppStoreApp, overwrite: Bool = true) {
        appStoreID = app.trackId
        if overwrite || bundleID.trimmed.isEmpty { bundleID = app.bundleId }
        if overwrite || screenshotURLs.isEmpty { screenshotURLs = app.screenshots }
        if overwrite || developer.trimmed.isEmpty { developer = app.artistName ?? app.sellerName ?? "" }
        if overwrite || genre.trimmed.isEmpty { genre = app.primaryGenreName ?? "" }
        if overwrite || appDescription.trimmed.isEmpty { appDescription = app.description ?? "" }
        rating = app.averageUserRating ?? 0
        ratingCount = app.userRatingCount ?? 0
        if overwrite || ageRating.trimmed.isEmpty { ageRating = app.contentAdvisoryRating ?? "" }
        if platform.trimmed.isEmpty { platform = "iOS" }
    }

    /// Fills game info from Wikidata/Wikipedia. With `overwrite` false only empty fields change.
    func apply(_ info: GameInfo, overwrite: Bool) {
        wikidataID = info.wikidataID
        if overwrite || releaseDate == nil, let date = info.releaseDate { releaseDate = date }
        if overwrite || genre.trimmed.isEmpty, !info.genres.isEmpty { genre = info.genres.prefix(2).joined(separator: ", ") }
        if overwrite || developer.trimmed.isEmpty, let first = info.developers.first { developer = first }
        if overwrite || publisher.trimmed.isEmpty, let first = info.publishers.first { publisher = first }
        if overwrite || appDescription.trimmed.isEmpty, let text = info.description, !text.isEmpty { appDescription = text }
        if platform.trimmed.isEmpty, let first = info.platforms.first { platform = first }
    }

    /// shortcuts://run-shortcut?name=<name> runs the shortcut, which opens the game.
    var launchURL: URL? {
        Game.shortcutURL(for: shortcutName)
    }

    var hasLaunchMethod: Bool {
        !bundleID.trimmed.isEmpty || !urlScheme.trimmed.isEmpty || !shortcutName.trimmed.isEmpty
    }

    var launchMethodSummary: String {
        var methods: [String] = []
        if !bundleID.trimmed.isEmpty { methods.append("App ID") }
        if !urlScheme.trimmed.isEmpty { methods.append("URL scheme") }
        if !shortcutName.trimmed.isEmpty { methods.append("Shortcut") }
        return methods.isEmpty ? "Not set" : methods.joined(separator: " → ")
    }

    /// "Played 3 times · 2 hours ago" or "Never played".
    var playSummary: String {
        guard let lastPlayed else { return "Never played" }
        if playSeconds >= 60 { return "Played \(playTimeText) · \(lastPlayed.shortRelativeText)" }
        let times = playCount == 1 ? "once" : (playCount == 2 ? "twice" : "\(playCount) times")
        return "Played \(times) · \(lastPlayed.shortRelativeText)"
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

    /// Same game for everyone all day, changes at midnight.
    static func gameOfTheDay(from games: [Game], on date: Date = .now) -> Game? {
        guard !games.isEmpty else { return nil }
        let candidates = games.filter { $0.coverData != nil || $0.backdropData != nil }
        let pool = (candidates.isEmpty ? games : candidates).sorted { $0.uuid.uuidString < $1.uuid.uuidString }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        return pool[day % pool.count]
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
