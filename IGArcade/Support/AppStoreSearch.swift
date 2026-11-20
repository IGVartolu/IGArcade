import Foundation

/// One app from Apple's public iTunes Search API.
struct AppStoreApp: Decodable, Identifiable, Equatable {
    let trackId: Int
    let trackName: String
    let bundleId: String
    let sellerName: String?
    let artistName: String?
    let primaryGenreName: String?
    let description: String?
    let averageUserRating: Double?
    let userRatingCount: Int?
    let contentAdvisoryRating: String?
    let artworkUrl100: String?
    let artworkUrl512: String?
    let screenshotUrls: [String]?
    let ipadScreenshotUrls: [String]?

    var id: Int { trackId }

    /// Screenshots in high resolution, iPad (usually landscape) first.
    var screenshots: [String] {
        let ipad = ipadScreenshotUrls ?? []
        let phone = screenshotUrls ?? []
        return Array((ipad.isEmpty ? phone : ipad).prefix(8)).map(AppStoreSearch.highResolution)
    }

    var bestScreenshot: String? { screenshots.first }
}

enum AppStoreSearch {
    private struct Response: Decodable {
        let results: [AppStoreApp]
    }

    private static var country: String {
        Locale.current.region?.identifier.lowercased() ?? "us"
    }

    /// Only the search term is sent to Apple.
    static func search(_ term: String) async throws -> [AppStoreApp] {
        try await fetch("https://itunes.apple.com/search", query: [
            "term": term, "entity": "software", "limit": "10", "country": country,
        ])
    }

    /// Looks up one app by bundle ID.
    /// The app behind an App Store link (apps.apple.com/…/id123456789).
    static func lookup(id: Int) async throws -> AppStoreApp? {
        try await fetch("https://itunes.apple.com/lookup", query: ["id": String(id), "country": country]).first
    }

    static func lookup(bundleID: String) async throws -> AppStoreApp? {
        try await fetch("https://itunes.apple.com/lookup", query: ["bundleId": bundleID, "country": country]).first
    }

    static func download(_ urlString: String?) async -> Data? {
        guard let urlString, let url = URL(string: urlString) else { return nil }
        return try? await URLSession.shared.data(from: url).0
    }

    /// Finds the App Store preview video on the app's public App Store page. Best effort:
    /// not every game has a preview, and Apple can change the page at any time.
    static func previewVideoURL(appID: Int) async -> String? {
        guard appID > 0, let url = URL(string: "https://apps.apple.com/\(country)/app/id\(appID)") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let html = String(data: data, encoding: .utf8) else { return nil }
        let page = html
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "\\u002F", with: "/")
            .replacingOccurrences(of: "&amp;", with: "&")
        for pattern in [#"https://[^"'\s<>\\]+?\.m3u8"#, #"https://[^"'\s<>\\]+?\.mp4"#] {
            if let range = page.range(of: pattern, options: .regularExpression) {
                return String(page[range])
            }
        }
        return nil
    }

    /// App Store image URLs end in a size like "392x696bb.jpg"; ask for a larger one.
    static func highResolution(_ urlString: String) -> String {
        guard var components = URLComponents(string: urlString) else { return urlString }
        var parts = components.path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let last = parts.last,
              last.range(of: #"^\d+x\d+\w*\.(jpg|jpeg|png|webp)$"#, options: .regularExpression) != nil
        else { return urlString }
        parts[parts.count - 1] = "1600x0w.jpg"
        components.path = parts.joined(separator: "/")
        return components.string ?? urlString
    }

    private static func fetch(_ base: String, query: [String: String]) async throws -> [AppStoreApp] {
        guard var components = URLComponents(string: base) else { return [] }
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { return [] }
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode(Response.self, from: data).results
    }
}

/// Fills in App Store details, artwork and preview video for a game.
@MainActor
enum MediaFetcher {
    /// Skips games checked in the last week unless `force` is set. Needs an app ID to avoid wrong matches.
    /// Current trailer sources; games checked with older ones get one extra trailer search.
    static let trailerSourcesVersion = 2

    static func refresh(_ game: Game, force: Bool = false) async {
        if !force, let checked = game.mediaCheckedAt, Date().timeIntervalSince(checked) < 7 * 24 * 3600 {
            await findMissingTrailer(game)
            return
        }
        let bundle = game.bundleID.trimmed
        let defaults = UserDefaults.standard
        func source(_ key: String, default value: Bool) -> Bool {
            defaults.object(forKey: key) as? Bool ?? value
        }
        let useAppStore = source(AppSettings.sourceAppStore, default: false)
        let useWikipedia = source(AppSettings.sourceWikipedia, default: true)
        let useSteam = source(AppSettings.sourceSteam, default: true)
        let useRetro = source(AppSettings.sourceRetro, default: true)
        let useNintendo = source(AppSettings.sourceNintendo, default: true)
        let useXbox = source(AppSettings.sourceXbox, default: true)
        let platformKey = Platforms.key(game.platform)
        let isNintendo = ["switch", "nintendo", "wii", "gamecube", "game boy", "snes", "nes", "3ds", "ds"]
            .contains { platformKey.contains($0) }
        let isSony = platformKey.contains("playstation") || platformKey.hasPrefix("ps")

        // Artwork candidates per source; the sharpest sources are tried first at the end.
        var xboxCovers: [String] = [], xboxBackgrounds: [String] = []
        var steamCovers: [String] = [], steamBackgrounds: [String] = []
        var nintendoCovers: [String] = [], nintendoBackgrounds: [String] = []
        var appCovers: [String] = [], appBackgrounds: [String] = []
        var wikiCovers: [String] = []
        func setTrailer(_ url: String?) {
            if game.previewVideoURL.isEmpty, game.localVideoName.isEmpty, let url, !url.isEmpty { game.previewVideoURL = url }
        }

        // App Store: details, icon, screenshots and preview video for games with an App Store app ID.
        if useAppStore, !bundle.isEmpty, let app = try? await AppStoreSearch.lookup(bundleID: bundle) {
            game.apply(app, overwrite: false)
            if let icon = app.artworkUrl512 {
                appCovers.append(icon.replacingOccurrences(of: "512x512bb", with: "1024x1024bb"))
            }
            appBackgrounds += app.screenshots
        }
        if useAppStore, game.appStoreID > 0, game.previewVideoURL.isEmpty, game.localVideoName.isEmpty {
            setTrailer(await AppStoreSearch.previewVideoURL(appID: game.appStoreID))
        }

        // Release date, genre, developer, publisher and description from Wikipedia/Wikidata.
        var tryAgainLater = false
        let missingInfo = game.releaseDate == nil || game.genre.trimmed.isEmpty || game.appDescription.trimmed.isEmpty
        if useWikipedia, missingInfo || game.coverData == nil {
            do {
                let info: GameInfo?
                if !game.wikidataID.isEmpty {
                    info = try await GameInfoService.info(for: game.wikidataID)
                } else {
                    info = try await GameInfoService.bestMatch(for: game.name, platform: game.platform)
                }
                if let info {
                    game.apply(info, overwrite: false)
                    if let image = info.imageURL { wikiCovers.append(image) }
                }
            } catch {
                // Offline or Wikimedia busy: don't mark as checked, so it's tried again next time.
                tryAgainLater = true
            }
        }

        // Exact store pages and trailers listed on Wikidata (Steam app, PlayStation Store, YouTube).
        let storeIDs = await GameInfoService.storeIDs(for: game.wikidataID)

        // Steam: sharp cover, 4K background, screenshots, trailer and info for games also on PC.
        var steamMatch: SteamSource.Result?
        if useSteam {
            if let appID = storeIDs.steamAppIDs.first { steamMatch = await SteamSource.lookup(appID: appID) }
            if steamMatch == nil { steamMatch = await SteamSource.lookup(name: game.name) }
        }
        if let steam = steamMatch {
            if game.releaseDate == nil { game.releaseDate = steam.releaseDate }
            if game.genre.trimmed.isEmpty, !steam.genres.isEmpty { game.genre = steam.genres.prefix(2).joined(separator: ", ") }
            if game.developer.trimmed.isEmpty, let first = steam.developers.first { game.developer = first }
            if game.publisher.trimmed.isEmpty, let first = steam.publishers.first { game.publisher = first }
            if game.appDescription.trimmed.isEmpty, let text = steam.description { game.appDescription = text }
            if game.screenshotURLs.isEmpty { game.screenshotURLs = steam.screenshots }
            setTrailer(steam.trailerURL)
            steamCovers.append(steam.coverURL)
            steamBackgrounds.append(steam.backgroundURL)
            steamBackgrounds += steam.screenshots.prefix(2)
        }

        // Xbox Store: 4K art, trailer and info for Xbox and PC games.
        if useXbox, !isNintendo, !isSony, let xbox = await XboxSource.lookup(name: game.name) {
            if game.releaseDate == nil { game.releaseDate = xbox.releaseDate }
            if game.genre.trimmed.isEmpty, let value = xbox.genre { game.genre = value }
            if game.developer.trimmed.isEmpty, let value = xbox.developer { game.developer = value }
            if game.publisher.trimmed.isEmpty, let value = xbox.publisher { game.publisher = value }
            if game.appDescription.trimmed.isEmpty, let text = xbox.description { game.appDescription = text }
            if game.screenshotURLs.isEmpty { game.screenshotURLs = xbox.screenshots }
            setTrailer(xbox.trailerURL)
            xboxCovers += [xbox.posterURL, xbox.boxArtURL].compactMap { $0 }
            xboxBackgrounds += [xbox.heroURL].compactMap { $0 } + xbox.screenshots.prefix(2)
        }

        // Nintendo eShop: info and official artwork for Switch and Switch 2 games.
        if useNintendo, platformKey.isEmpty || platformKey.contains("switch"),
           let eshop = await NintendoSource.lookup(name: game.name, platform: game.platform) {
            if game.platform.trimmed.isEmpty { game.platform = eshop.system }
            if game.releaseDate == nil { game.releaseDate = eshop.releaseDate }
            if game.publisher.trimmed.isEmpty, let value = eshop.publisher { game.publisher = value }
            if game.genre.trimmed.isEmpty, !eshop.genres.isEmpty { game.genre = eshop.genres.prefix(2).joined(separator: ", ") }
            if game.appDescription.trimmed.isEmpty, let text = eshop.description { game.appDescription = text }
            if game.ageRating.trimmed.isEmpty, let value = eshop.ageRating { game.ageRating = value }
            // The largest sizes Nintendo publishes: 1600 px banners and 800 px square art.
            if let wide = eshop.wideImageURL { nintendoBackgrounds += [nintendoSize(wide, "1600w"), wide] }
            if let square = eshop.squareImageURL { nintendoCovers += [nintendoSize(square, "800w"), square] }
        }

        // Pick the first sharp image, best sources first.
        if game.coverData == nil,
           let data = await ImageQuality.firstSharp(xboxCovers + steamCovers + nintendoCovers + appCovers + wikiCovers,
                                                    background: false) {
            game.coverData = ImageProcessor.coverData(from: data, maxDimension: 1200)
            GamePalette.invalidate(game)
        }
        if game.backdropData == nil,
           let data = await ImageQuality.firstSharp(xboxBackgrounds + steamBackgrounds + nintendoBackgrounds + appBackgrounds,
                                                    background: true) {
            game.backdropData = ImageProcessor.coverData(from: data, maxDimension: 2560)
        }

        // Retro covers (Libretro) for NES to PS2 games, when still missing and sharp enough.
        if useRetro, game.coverData == nil || game.backdropData == nil, RetroSource.supports(platform: game.platform) {
            let art = await RetroSource.lookup(names: [game.name], platform: game.platform)
            if game.coverData == nil, let data = art.cover,
               let size = ImageQuality.pixelSize(of: data), ImageQuality.isSharpCover(size) {
                game.coverData = ImageProcessor.coverData(from: data)
                GamePalette.invalidate(game)
            }
            if game.backdropData == nil, let data = art.shot,
               let size = ImageQuality.pixelSize(of: data), ImageQuality.isSharpBackground(size) {
                game.backdropData = ImageProcessor.coverData(from: data, maxDimension: 2560)
            }
        }
        // Still no trailer: PlayStation Store, Internet Archive, then YouTube.
        if !game.hasTrailer {
            var options = TrailerFinder.Options.fromSettings(platform: game.platform)
            options.steam = false
            options.xbox = false
            if let found = await TrailerFinder.find(name: game.name, platform: game.platform, wikidataID: game.wikidataID,
                                                    firstOnly: true, options: options).first {
                setTrailer(found.reference)
            }
        }
        game.trailerSourcesVersion = trailerSourcesVersion
        if !tryAgainLater { game.mediaCheckedAt = .now }
        try? game.modelContext?.save()
    }

    /// Games checked before the newer trailer sources existed: one trailer-only search.
    private static func findMissingTrailer(_ game: Game) async {
        guard game.trailerSourcesVersion < trailerSourcesVersion else { return }
        game.trailerSourcesVersion = trailerSourcesVersion
        if !game.hasTrailer,
           let found = await TrailerFinder.find(name: game.name, platform: game.platform, wikidataID: game.wikidataID,
                                                firstOnly: true).first,
           game.previewVideoURL.isEmpty, game.localVideoName.isEmpty {
            game.previewVideoURL = found.reference
        }
        try? game.modelContext?.save()
    }

    /// Nintendo image names end in the width ("_image500w.jpg"); larger widths often exist.
    private static func nintendoSize(_ url: String, _ width: String) -> String {
        url.replacingOccurrences(of: "[0-9]+w(\\.[a-zA-Z]+)$", with: width + "$1", options: .regularExpression)
    }
}
