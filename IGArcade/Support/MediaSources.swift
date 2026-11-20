import Foundation

/// Steam store pages: sharp covers, 4K backgrounds, screenshots, trailers and basic info
/// for games that are also sold on PC. Public store data, no key needed; only the game name is sent.
enum SteamSource {
    struct Result {
        var appID: Int
        var title: String
        var releaseDate: Date?
        var genres: [String] = []
        var developers: [String] = []
        var publishers: [String] = []
        var description: String?
        var screenshots: [String] = []
        var trailerURL: String?

        var coverURL: String { "https://shared.steamstatic.com/store_item_assets/steam/apps/\(appID)/library_600x900_2x.jpg" }
        var backgroundURL: String { "https://shared.steamstatic.com/store_item_assets/steam/apps/\(appID)/library_hero.jpg" }
    }

    /// Extra words a Steam title may have and still be the same game.
    private static let allowedExtras: Set<String> = [
        "anniversary", "remastered", "remaster", "definitive", "deluxe", "complete", "goty", "year",
        "hd", "collection", "enhanced", "pc", "edition", "director", "cut", "ultimate", "standard", "classic",
    ]

    static func lookup(name: String) async -> Result? {
        guard var search = URLComponents(string: "https://store.steampowered.com/api/storesearch/") else { return nil }
        search.queryItems = [URLQueryItem(name: "term", value: name), URLQueryItem(name: "l", value: "english"),
                             URLQueryItem(name: "cc", value: "us")]
        guard let url = search.url,
              let json = await getJSON(url),
              let items = json["items"] as? [[String: Any]] else { return nil }

        let wanted = GameInfoService.tokens(GameInfoService.expand(name))
        guard !wanted.isEmpty else { return nil }
        // Same game only: every word you typed is in the Steam title, and anything extra is an edition word.
        let match = items.first { item in
            guard let title = item["name"] as? String else { return false }
            let have = GameInfoService.tokens(title)
            return wanted.isSubset(of: have) && have.subtracting(wanted).isSubset(of: allowedExtras)
        }
        guard let match, let appID = match["id"] as? Int else { return nil }
        return await lookup(appID: appID, title: match["name"] as? String ?? name)
    }

    /// Details for an exact Steam app (for example the ID Wikidata lists for a game).
    static func lookup(appID: Int, title: String = "") async -> Result? {
        var result = Result(appID: appID, title: title)
        guard let detailsURL = URL(string: "https://store.steampowered.com/api/appdetails?appids=\(appID)&l=english"),
              let details = await getJSON(detailsURL),
              let entry = details["\(appID)"] as? [String: Any],
              let data = entry["data"] as? [String: Any] else { return title.isEmpty ? nil : result }
        if result.title.isEmpty { result.title = data["name"] as? String ?? "" }

        if let release = data["release_date"] as? [String: Any], let text = release["date"] as? String {
            result.releaseDate = parseDate(text)
        }
        result.genres = ((data["genres"] as? [[String: Any]]) ?? []).compactMap { $0["description"] as? String }
        result.developers = (data["developers"] as? [String]) ?? []
        result.publishers = (data["publishers"] as? [String]) ?? []
        result.description = (data["short_description"] as? String).map(stripHTML)
        result.screenshots = Array(((data["screenshots"] as? [[String: Any]]) ?? [])
            .compactMap { $0["path_full"] as? String }.prefix(8))
        if let movie = (data["movies"] as? [[String: Any]])?.first {
            result.trailerURL = (movie["hls_h264"] as? String)
                ?? ((movie["mp4"] as? [String: Any])?["max"] as? String)
        }
        return result
    }

    private static func parseDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["d MMM, yyyy", "MMM d, yyyy", "d MMMM, yyyy", "MMMM d, yyyy", "MMM yyyy", "yyyy"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    private static func stripHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .trimmed
    }

    private static func getJSON(_ url: URL) async -> [String: Any]? {
        var request = URLRequest(url: url)
        request.setValue("IGArcade/1.15 (personal iOS game launcher)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

/// Libretro's free thumbnail collection: box art and in-game shots for retro consoles (NES to PS2).
/// Works when the game's platform is set and its name matches the cartridge/disc name.
enum RetroSource {
    static let systems: [String: String] = [
        "nes": "Nintendo - Nintendo Entertainment System",
        "snes": "Nintendo - Super Nintendo Entertainment System",
        "super nintendo": "Nintendo - Super Nintendo Entertainment System",
        "nintendo 64": "Nintendo - Nintendo 64", "n64": "Nintendo - Nintendo 64",
        "game boy": "Nintendo - Game Boy", "gb": "Nintendo - Game Boy",
        "game boy color": "Nintendo - Game Boy Color", "gbc": "Nintendo - Game Boy Color",
        "game boy advance": "Nintendo - Game Boy Advance", "gba": "Nintendo - Game Boy Advance",
        "nintendo ds": "Nintendo - Nintendo DS", "ds": "Nintendo - Nintendo DS",
        "nintendo 3ds": "Nintendo - Nintendo 3DS", "3ds": "Nintendo - Nintendo 3DS",
        "gamecube": "Nintendo - GameCube", "wii": "Nintendo - Wii",
        "playstation": "Sony - PlayStation", "playstation 1": "Sony - PlayStation", "ps1": "Sony - PlayStation",
        "playstation 2": "Sony - PlayStation 2", "ps2": "Sony - PlayStation 2",
        "psp": "Sony - PlayStation Portable",
        "sega genesis": "Sega - Mega Drive - Genesis", "genesis": "Sega - Mega Drive - Genesis",
        "mega drive": "Sega - Mega Drive - Genesis", "dreamcast": "Sega - Dreamcast",
    ]

    static func supports(platform: String) -> Bool {
        systems[Platforms.key(platform)] != nil
    }

    /// Box art and an in-game shot, trying the usual region names ("(USA)", "(Europe)", …).
    static func lookup(names: [String], platform: String) async -> (cover: Data?, shot: Data?) {
        guard let system = systems[Platforms.key(platform)] else { return (nil, nil) }
        let regions = [" (USA)", " (World)", " (Europe)", " (USA, Europe)", " (Japan, USA)", ""]
        var seen = Set<String>()
        for name in names where !name.trimmed.isEmpty {
            for region in regions {
                let file = safeName(name.trimmed) + region
                guard seen.insert(file).inserted else { continue }
                if let cover = await fetch(system: system, kind: "Named_Boxarts", file: file) {
                    let shot = await fetch(system: system, kind: "Named_Snaps", file: file)
                    return (cover, shot)
                }
            }
        }
        return (nil, nil)
    }

    /// Libretro replaces these characters in file names with "_".
    static func safeName(_ name: String) -> String {
        var result = name
        for character in ["&", "*", "/", ":", "`", "<", ">", "?", "\\", "|", "\""] {
            result = result.replacingOccurrences(of: character, with: "_")
        }
        return result
    }

    private static func fetch(system: String, kind: String, file: String) async -> Data? {
        let path = "/\(system)/\(kind)/\(file).png"
        guard let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://thumbnails.libretro.com" + encoded) else { return nil }
        var request = URLRequest(url: url)
        request.setValue("IGArcade/1.15 (personal iOS game launcher)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 12
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { return nil }
        return data
    }
}
