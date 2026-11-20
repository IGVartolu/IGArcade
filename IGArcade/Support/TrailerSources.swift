import Foundation

/// One trailer found online, for the automatic lookup and the editor's "Find trailers" list.
struct TrailerCandidate: Identifiable, Hashable {
    let source: String      // "Steam", "PlayStation", "Xbox", "Internet Archive", "YouTube"
    let title: String
    /// A video link AVPlayer can play, or "youtube:<video ID>".
    let reference: String
    var id: String { reference }
    var isYouTube: Bool { reference.hasPrefix("youtube:") }
}

/// PlayStation Store trailers. Uses the exact store pages Wikidata lists for a game.
enum PlayStationSource {
    static func trailer(concepts: [String], products: [String]) async -> String? {
        let pages = concepts.map { "https://store.playstation.com/en-us/concept/\($0)" }
            + products.map { "https://store.playstation.com/en-us/product/\($0)" }
        for page in pages.prefix(3) {
            guard let url = URL(string: page), let html = await TrailerFinder.text(url, browser: true) else { continue }
            // The page data lists media as {"role":"PREVIEW","type":"VIDEO","url":"…mp4"}.
            if let video = TrailerFinder.firstMatch(#""type":"VIDEO","url":"(https://[^"]+\.mp4)""#, in: html) {
                return video
            }
        }
        return nil
    }
}

/// Internet Archive: many older trailers (E3, TV spots). Free public search, no key.
enum ArchiveSource {
    static func trailer(name: String) async -> TrailerCandidate? {
        guard var search = URLComponents(string: "https://archive.org/advancedsearch.php") else { return nil }
        search.queryItems = [
            URLQueryItem(name: "q", value: "title:(\(name) trailer) AND mediatype:movies"),
            URLQueryItem(name: "fl[]", value: "identifier"),
            URLQueryItem(name: "fl[]", value: "title"),
            URLQueryItem(name: "rows", value: "8"),
            URLQueryItem(name: "output", value: "json"),
        ]
        guard let url = search.url, let json = await TrailerFinder.json(url),
              let docs = (json["response"] as? [String: Any])?["docs"] as? [[String: Any]] else { return nil }
        let wanted = GameInfoService.tokens(GameInfoService.expand(name))
        guard !wanted.isEmpty else { return nil }
        for doc in docs {
            guard let identifier = doc["identifier"] as? String, let title = doc["title"] as? String else { continue }
            // Same game only: every word of the name is in the title, and no other numbers (so not "Halo 4" for "Halo 3").
            let have = GameInfoService.tokens(title)
            guard wanted.isSubset(of: have) else { continue }
            let extraNumbers = have.subtracting(wanted).filter { Int($0) != nil && $0.count < 3 }
            guard extraNumbers.isEmpty else { continue }
            if let file = await mp4(in: identifier) {
                return TrailerCandidate(source: "Internet Archive", title: title, reference: file)
            }
        }
        return nil
    }

    private static func mp4(in identifier: String) async -> String? {
        guard let url = URL(string: "https://archive.org/metadata/\(identifier)"),
              let json = await TrailerFinder.json(url),
              let files = json["files"] as? [[String: Any]] else { return nil }
        let videos = files.compactMap { file -> (name: String, size: Int)? in
            guard let name = file["name"] as? String, name.lowercased().hasSuffix(".mp4") else { return nil }
            return (name, Int(file["size"] as? String ?? "") ?? 0)
        }
        // The largest MP4 is usually the original quality.
        guard let best = videos.max(by: { $0.size < $1.size }),
              let encoded = best.name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return "https://archive.org/download/\(identifier)/\(encoded)"
    }
}

/// Finds trailers in every source, best first:
/// Steam, PlayStation and Xbox (official, sharp, play everywhere), then Internet Archive, then YouTube
/// (plays in YouTube's own player, which may show ads, and not as a moving background).
enum TrailerFinder {
    struct Options {
        var steam = true, playStation = true, xbox = true, archive = true, youTube = true
        var isNintendo = false, isSony = false

        static func fromSettings(platform: String) -> Options {
            let defaults = UserDefaults.standard
            func on(_ key: String) -> Bool { defaults.object(forKey: key) as? Bool ?? true }
            let key = Platforms.key(platform)
            var options = Options(steam: on(AppSettings.sourceSteam), playStation: on(AppSettings.sourcePlayStation),
                                  xbox: on(AppSettings.sourceXbox), archive: on(AppSettings.sourceArchive),
                                  youTube: on(AppSettings.sourceYouTube))
            options.isNintendo = ["switch", "nintendo", "wii", "gamecube", "game boy", "snes", "nes", "3ds", "ds"]
                .contains { key.contains($0) }
            options.isSony = key.contains("playstation") || key.hasPrefix("ps")
            return options
        }
    }

    /// All trailers found (for the editor). `firstOnly` stops at the first one (automatic lookup).
    static func find(name: String, platform: String, wikidataID: String, firstOnly: Bool = false,
                     options: Options? = nil) async -> [TrailerCandidate] {
        let options = options ?? .fromSettings(platform: platform)
        var found: [TrailerCandidate] = []
        let ids = await GameInfoService.storeIDs(for: wikidataID)

        if options.steam {
            var steamResults: [SteamSource.Result] = []
            for appID in ids.steamAppIDs.prefix(2) {
                if let result = await SteamSource.lookup(appID: appID) { steamResults.append(result) }
            }
            if steamResults.isEmpty, let result = await SteamSource.lookup(name: name) { steamResults.append(result) }
            for result in steamResults {
                if let trailer = result.trailerURL {
                    found.append(TrailerCandidate(source: "Steam", title: result.title, reference: trailer))
                }
            }
            if firstOnly, !found.isEmpty { return found }
        }
        if options.playStation, !options.isNintendo,
           let video = await PlayStationSource.trailer(concepts: ids.playStationConcepts, products: ids.playStationProducts) {
            found.append(TrailerCandidate(source: "PlayStation", title: name, reference: video))
            if firstOnly { return found }
        }
        if options.xbox, !options.isNintendo, !options.isSony,
           let xbox = await XboxSource.lookup(name: name), let trailer = xbox.trailerURL {
            found.append(TrailerCandidate(source: "Xbox", title: xbox.title, reference: trailer))
            if firstOnly { return found }
        }
        if options.archive, let archive = await ArchiveSource.trailer(name: name) {
            found.append(archive)
            if firstOnly { return found }
        }
        if options.youTube {
            for video in ids.youTubeVideos.prefix(3) {
                found.append(TrailerCandidate(source: "YouTube", title: name, reference: "youtube:\(video)"))
            }
        }
        return found
    }

    /// Accepts youtube.com/watch?v=, youtu.be/, /shorts/ and /embed/ links, or a bare 11-character ID.
    static func youTubeID(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil { return trimmed }
        let patterns = [#"[?&]v=([A-Za-z0-9_-]{11})"#, #"youtu\.be/([A-Za-z0-9_-]{11})"#,
                        #"/(?:shorts|embed|live)/([A-Za-z0-9_-]{11})"#]
        for pattern in patterns {
            if let id = firstMatch(pattern, in: trimmed) { return id }
        }
        return nil
    }

    // MARK: - Helpers

    static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    static func text(_ url: URL, browser: Bool = false) async -> String? {
        var request = URLRequest(url: url)
        request.setValue(browser
                         ? "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
                         : "IGArcade/1.29 (personal iOS game launcher)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func json(_ url: URL) async -> [String: Any]? {
        guard let text = await text(url), let data = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}
