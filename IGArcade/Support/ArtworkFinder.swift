import Foundation

/// One image found online for a game.
struct ArtworkCandidate: Identifiable, Hashable {
    enum Shape: Hashable { case tall, square, wide }

    var id: String { url }
    /// Best (largest) version.
    let url: String
    /// Smaller version to try if the large one doesn't exist.
    var fallbackURL: String?
    let source: String
    let label: String
    let shape: Shape
}

/// Collects covers, box art, banners and screenshots for a game from several free sources at once:
/// Steam, Nintendo (eShop Europe), Wikipedia, Libretro (retro consoles) and, if switched on, the App Store.
/// No keys needed; only the game name is sent.
enum ArtworkFinder {
    static let sources = ["Xbox", "Steam", "Nintendo", "Wikipedia", "Retro", "App Store"]

    static func search(name: String, platform: String, includeAppStore: Bool) async -> [ArtworkCandidate] {
        let query = name.trimmed
        guard !query.isEmpty else { return [] }
        return await withTaskGroup(of: [ArtworkCandidate].self) { group in
            group.addTask { await steam(query) }
            group.addTask { await nintendo(query) }
            group.addTask { await wikipedia(query) }
            group.addTask { await retro(query, platform: platform) }
            group.addTask { await xbox(query) }
            if includeAppStore { group.addTask { await appStore(query) } }
            var all: [ArtworkCandidate] = []
            for await part in group { all += part }
            var seen = Set<String>()
            return all.filter { seen.insert($0.url).inserted }
        }
    }

    // MARK: - Steam

    private static func steam(_ name: String) async -> [ArtworkCandidate] {
        guard var search = URLComponents(string: "https://store.steampowered.com/api/storesearch/") else { return [] }
        search.queryItems = [URLQueryItem(name: "term", value: name), URLQueryItem(name: "l", value: "english"),
                             URLQueryItem(name: "cc", value: "us")]
        guard let url = search.url, let json = await getJSON(url),
              let items = json["items"] as? [[String: Any]] else { return [] }

        let wanted = GameInfoService.tokens(GameInfoService.expand(name))
        let matching = items.filter { item in
            guard let title = item["name"] as? String else { return false }
            return wanted.isSubset(of: GameInfoService.tokens(title))
        }
        let picks = Array((matching.isEmpty ? items : matching).prefix(3))

        var result: [ArtworkCandidate] = []
        for item in picks {
            guard let id = item["id"] as? Int else { continue }
            let title = item["name"] as? String ?? name
            let base = "https://shared.steamstatic.com/store_item_assets/steam/apps/\(id)/"
            result.append(ArtworkCandidate(url: base + "library_600x900_2x.jpg", fallbackURL: base + "library_600x900.jpg",
                                           source: "Steam", label: "\(title) · Cover", shape: .tall))
            result.append(ArtworkCandidate(url: base + "library_hero.jpg", source: "Steam",
                                           label: "\(title) · Hero 4K", shape: .wide))
            result.append(ArtworkCandidate(url: base + "page_bg_raw.jpg", source: "Steam",
                                           label: "\(title) · Store background", shape: .wide))
            result.append(ArtworkCandidate(url: base + "header.jpg", source: "Steam",
                                           label: "\(title) · Banner", shape: .wide))
        }
        // Screenshots of the best match.
        if let first = picks.first, let id = first["id"] as? Int,
           let detailsURL = URL(string: "https://store.steampowered.com/api/appdetails?appids=\(id)&l=english"),
           let details = await getJSON(detailsURL),
           let data = (details["\(id)"] as? [String: Any])?["data"] as? [String: Any] {
            let shots = ((data["screenshots"] as? [[String: Any]]) ?? []).compactMap { $0["path_full"] as? String }
            for (index, shot) in shots.prefix(10).enumerated() {
                result.append(ArtworkCandidate(url: shot, source: "Steam", label: "Screenshot \(index + 1)", shape: .wide))
            }
        }
        return result
    }

    // MARK: - Xbox

    private static func xbox(_ name: String) async -> [ArtworkCandidate] {
        guard let result = await XboxSource.lookup(name: name) else { return [] }
        var items: [ArtworkCandidate] = []
        if let poster = result.posterURL {
            items.append(ArtworkCandidate(url: poster, source: "Xbox", label: "\(result.title) · Poster", shape: .tall))
        }
        if let hero = result.heroURL {
            items.append(ArtworkCandidate(url: hero, source: "Xbox", label: "\(result.title) · Hero 4K", shape: .wide))
        }
        if let box = result.boxArtURL {
            items.append(ArtworkCandidate(url: box, source: "Xbox", label: "\(result.title) · Box art", shape: .square))
        }
        for (index, shot) in result.screenshots.enumerated() {
            items.append(ArtworkCandidate(url: shot, source: "Xbox", label: "Screenshot \(index + 1)", shape: .wide))
        }
        return items
    }

    // MARK: - Nintendo

    private static func nintendo(_ name: String) async -> [ArtworkCandidate] {
        guard var components = URLComponents(string: "https://searching.nintendo-europe.com/en/select") else { return [] }
        components.queryItems = [
            URLQueryItem(name: "q", value: GameInfoService.expand(name)),
            URLQueryItem(name: "fq", value: "type:GAME"),
            URLQueryItem(name: "rows", value: "8"),
            URLQueryItem(name: "wt", value: "json"),
        ]
        guard let url = components.url, let json = await getJSON(url),
              let docs = (json["response"] as? [String: Any])?["docs"] as? [[String: Any]] else { return [] }

        let wanted = GameInfoService.tokens(GameInfoService.expand(name))
        let matching = docs.filter { doc in
            guard let title = doc["title"] as? String else { return false }
            return wanted.isSubset(of: GameInfoService.tokens(title))
        }
        var result: [ArtworkCandidate] = []
        for doc in (matching.isEmpty ? docs : matching).prefix(3) {
            let title = doc["title"] as? String ?? name
            let system = ((doc["system_names_txt"] as? [String]) ?? []).first.map { " (\($0))" } ?? ""
            if let box = fullURL(doc["image_url"] as? String) {
                result.append(ArtworkCandidate(url: box, source: "Nintendo", label: "\(title)\(system) · Box art", shape: .tall))
            }
            if let square = fullURL(doc["image_url_sq_s"] as? String) {
                result.append(ArtworkCandidate(url: bigger(square, "800w"), fallbackURL: square, source: "Nintendo",
                                               label: "\(title) · Square art", shape: .square))
            }
            if let wide = fullURL((doc["image_url_h2x1_s"] as? String) ?? (doc["image_url_h16x9_s"] as? String)) {
                result.append(ArtworkCandidate(url: bigger(wide, "1600w"), fallbackURL: wide, source: "Nintendo",
                                               label: "\(title) · Banner", shape: .wide))
            }
        }
        return result
    }

    /// Nintendo image names end in the width, e.g. "_image500w.jpg"; larger widths often exist.
    private static func bigger(_ url: String, _ width: String) -> String {
        url.replacingOccurrences(of: "[0-9]+w(\\.[a-zA-Z]+)$", with: width + "$1", options: .regularExpression)
    }

    private static func fullURL(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text.hasPrefix("//") ? "https:" + text : text
    }

    // MARK: - Wikipedia

    private static func wikipedia(_ name: String) async -> [ArtworkCandidate] {
        // 1. The game's article and its main image.
        guard let searchURL = wikiURL([
            "action": "query", "generator": "search", "gsrsearch": "\(GameInfoService.expand(name)) video game",
            "gsrlimit": "3", "prop": "pageimages", "piprop": "original", "format": "json",
        ]), let json = await getJSON(searchURL),
              let pages = (json["query"] as? [String: Any])?["pages"] as? [String: Any] else { return [] }

        let sorted = pages.values.compactMap { $0 as? [String: Any] }
            .sorted { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }
        var result: [ArtworkCandidate] = []
        for page in sorted {
            if let source = (page["original"] as? [String: Any])?["source"] as? String,
               !source.lowercased().hasSuffix(".svg") {
                let title = page["title"] as? String ?? name
                result.append(ArtworkCandidate(url: source, source: "Wikipedia", label: "\(title) · Article image", shape: .tall))
            }
        }
        // 2. Other pictures in the top article (screenshots, logos).
        if let top = sorted.first?["title"] as? String,
           let imagesURL = wikiURL([
               "action": "query", "generator": "images", "titles": top, "gimlimit": "30",
               "prop": "imageinfo", "iiprop": "url|size|mime", "format": "json",
           ]), let json = await getJSON(imagesURL),
           let files = (json["query"] as? [String: Any])?["pages"] as? [String: Any] {
            for case let file as [String: Any] in files.values {
                guard let info = (file["imageinfo"] as? [[String: Any]])?.first,
                      let url = info["url"] as? String,
                      let mime = info["mime"] as? String, mime == "image/jpeg" || mime == "image/png",
                      let width = info["width"] as? Int, let height = info["height"] as? Int,
                      width >= 320, height >= 180,
                      !result.contains(where: { $0.url == url }) else { continue }
                let shape: ArtworkCandidate.Shape = width > height * 5 / 4 ? .wide : (height > width * 5 / 4 ? .tall : .square)
                let fileName = (file["title"] as? String ?? "").replacingOccurrences(of: "File:", with: "")
                result.append(ArtworkCandidate(url: url, source: "Wikipedia", label: fileName, shape: shape))
            }
        }
        return result
    }

    private static func wikiURL(_ query: [String: String]) -> URL? {
        var components = URLComponents(string: "https://en.wikipedia.org/w/api.php")
        components?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        return components?.url
    }

    // MARK: - Libretro (retro consoles)

    private static func retro(_ name: String, platform: String) async -> [ArtworkCandidate] {
        guard let system = RetroSource.systems[Platforms.key(platform)] else { return [] }
        let regions = [" (USA)", " (World)", " (Europe)", " (USA, Europe)", " (Japan, USA)", ""]
        for region in regions {
            let file = RetroSource.safeName(name) + region
            guard let box = retroURL(system, "Named_Boxarts", file), await exists(box) else { continue }
            var result = [ArtworkCandidate(url: box, source: "Retro", label: "\(file) · Box art", shape: .tall)]
            if let title = retroURL(system, "Named_Titles", file) {
                result.append(ArtworkCandidate(url: title, source: "Retro", label: "Title screen", shape: .wide))
            }
            if let snap = retroURL(system, "Named_Snaps", file) {
                result.append(ArtworkCandidate(url: snap, source: "Retro", label: "In-game", shape: .wide))
            }
            return result
        }
        return []
    }

    private static func retroURL(_ system: String, _ kind: String, _ file: String) -> String? {
        let path = "/\(system)/\(kind)/\(file).png"
        return path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed).map { "https://thumbnails.libretro.com" + $0 }
    }

    private static func exists(_ urlString: String) async -> Bool {
        guard let url = URL(string: urlString) else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 10
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    // MARK: - App Store

    private static func appStore(_ name: String) async -> [ArtworkCandidate] {
        guard var components = URLComponents(string: "https://itunes.apple.com/search") else { return [] }
        components.queryItems = [URLQueryItem(name: "term", value: name), URLQueryItem(name: "entity", value: "software"),
                                 URLQueryItem(name: "limit", value: "3")]
        guard let url = components.url, let json = await getJSON(url),
              let apps = json["results"] as? [[String: Any]] else { return [] }
        var result: [ArtworkCandidate] = []
        for app in apps {
            let title = app["trackName"] as? String ?? name
            if let icon = app["artworkUrl512"] as? String {
                result.append(ArtworkCandidate(url: icon.replacingOccurrences(of: "512x512bb", with: "1024x1024bb"),
                                               fallbackURL: icon, source: "App Store", label: "\(title) · Icon", shape: .square))
            }
            let shots = ((app["ipadScreenshotUrls"] as? [String]) ?? []) + ((app["screenshotUrls"] as? [String]) ?? [])
            for shot in shots.prefix(4) {
                result.append(ArtworkCandidate(url: shot, source: "App Store", label: "\(title) · Screenshot", shape: .wide))
            }
        }
        return result
    }

    // MARK: - Download

    /// Full image data for a candidate or a picture tapped on a web page (also handles data: URLs).
    static func download(_ urlString: String, fallback: String? = nil) async -> Data? {
        if urlString.hasPrefix("data:"), let comma = urlString.firstIndex(of: ",") {
            let payload = String(urlString[urlString.index(after: comma)...])
            return Data(base64Encoded: payload) ?? payload.removingPercentEncoding?.data(using: .utf8)
        }
        for candidate in [urlString, fallback].compactMap({ $0 }) {
            guard let url = URL(string: candidate) else { continue }
            var request = URLRequest(url: url)
            request.setValue("Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                             forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 20
            if let (data, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode ?? 200 < 400, !data.isEmpty {
                return data
            }
        }
        return nil
    }

    private static func getJSON(_ url: URL) async -> [String: Any]? {
        var request = URLRequest(url: url)
        request.setValue("IGArcade/1.19 (personal iOS game launcher)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}
