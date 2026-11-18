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
    static func refresh(_ game: Game, force: Bool = false) async {
        if !force, let checked = game.mediaCheckedAt, Date().timeIntervalSince(checked) < 7 * 24 * 3600 { return }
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

        if useAppStore, !bundle.isEmpty, let app = try? await AppStoreSearch.lookup(bundleID: bundle) {
            game.apply(app, overwrite: false)
            if game.coverData == nil, let data = await AppStoreSearch.download(app.artworkUrl512) {
                game.coverData = ImageProcessor.coverData(from: data)
                GamePalette.invalidate(game)
            }
            if game.backdropData == nil, let data = await AppStoreSearch.download(app.bestScreenshot) {
                game.backdropData = ImageProcessor.coverData(from: data, maxDimension: 2560)
            }
        }
        if useAppStore, game.previewVideoURL.isEmpty, game.appStoreID > 0,
           let video = await AppStoreSearch.previewVideoURL(appID: game.appStoreID) {
            game.previewVideoURL = video
        }
        // Release date, genre, developer, publisher and description from Wikipedia/Wikidata.
        var tryAgainLater = false
        let missingInfo = game.releaseDate == nil || game.genre.trimmed.isEmpty || game.appDescription.trimmed.isEmpty
        if useWikipedia, missingInfo {
            do {
                let info: GameInfo?
                if !game.wikidataID.isEmpty {
                    info = try await GameInfoService.info(for: game.wikidataID)
                } else {
                    info = try await GameInfoService.bestMatch(for: game.name, platform: game.platform)
                }
                if let info {
                    game.apply(info, overwrite: false)
                    if game.coverData == nil, let data = await AppStoreSearch.download(info.imageURL) {
                        game.coverData = ImageProcessor.coverData(from: data)
                        GamePalette.invalidate(game)
                    }
                }
            } catch {
                // Offline or Wikimedia busy: don't mark as checked, so it's tried again next time.
                tryAgainLater = true
            }
        }
        // Steam: sharp cover, 4K background, screenshots, trailer and info for games also on PC.
        if useSteam, let steam = await SteamSource.lookup(name: game.name) {
            if game.releaseDate == nil { game.releaseDate = steam.releaseDate }
            if game.genre.trimmed.isEmpty, !steam.genres.isEmpty { game.genre = steam.genres.prefix(2).joined(separator: ", ") }
            if game.developer.trimmed.isEmpty, let first = steam.developers.first { game.developer = first }
            if game.publisher.trimmed.isEmpty, let first = steam.publishers.first { game.publisher = first }
            if game.appDescription.trimmed.isEmpty, let text = steam.description { game.appDescription = text }
            if game.screenshotURLs.isEmpty { game.screenshotURLs = steam.screenshots }
            if game.previewVideoURL.isEmpty, game.localVideoName.isEmpty, let trailer = steam.trailerURL {
                game.previewVideoURL = trailer
            }
            if game.coverData == nil, let data = await AppStoreSearch.download(steam.coverURL) {
                game.coverData = ImageProcessor.coverData(from: data, maxDimension: 1200)
                GamePalette.invalidate(game)
            }
            if game.backdropData == nil, let data = await AppStoreSearch.download(steam.backgroundURL) {
                game.backdropData = ImageProcessor.coverData(from: data, maxDimension: 2560)
            }
        }
        // Nintendo eShop: info and official artwork for Switch and Switch 2 games.
        let platformKey = Platforms.key(game.platform)
        if useNintendo, platformKey.isEmpty || platformKey.contains("switch"),
           let eshop = await NintendoSource.lookup(name: game.name, platform: game.platform) {
            if game.platform.trimmed.isEmpty { game.platform = eshop.system }
            if game.releaseDate == nil { game.releaseDate = eshop.releaseDate }
            if game.publisher.trimmed.isEmpty, let value = eshop.publisher { game.publisher = value }
            if game.genre.trimmed.isEmpty, !eshop.genres.isEmpty { game.genre = eshop.genres.prefix(2).joined(separator: ", ") }
            if game.appDescription.trimmed.isEmpty, let text = eshop.description { game.appDescription = text }
            if game.ageRating.trimmed.isEmpty, let value = eshop.ageRating { game.ageRating = value }
            if game.backdropData == nil, let data = await AppStoreSearch.download(eshop.wideImageURL) {
                game.backdropData = ImageProcessor.coverData(from: data, maxDimension: 2560)
            }
            if game.coverData == nil, let data = await AppStoreSearch.download(eshop.squareImageURL) {
                game.coverData = ImageProcessor.coverData(from: data)
                GamePalette.invalidate(game)
            }
        }
        // Retro covers (Libretro) for NES to PS2 games, when cover or background is still missing.
        if useRetro, game.coverData == nil || game.backdropData == nil, RetroSource.supports(platform: game.platform) {
            let art = await RetroSource.lookup(names: [game.name], platform: game.platform)
            if game.coverData == nil, let data = art.cover {
                game.coverData = ImageProcessor.coverData(from: data)
                GamePalette.invalidate(game)
            }
            if game.backdropData == nil, let data = art.shot {
                game.backdropData = ImageProcessor.coverData(from: data, maxDimension: 2560)
            }
        }
        if !tryAgainLater { game.mediaCheckedAt = .now }
        try? game.modelContext?.save()
    }
}
