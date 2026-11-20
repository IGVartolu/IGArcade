import Foundation

/// A video game found on Wikipedia/Wikidata.
struct GameInfoCandidate: Identifiable, Hashable {
    let id: String          // Wikidata ID, e.g. "Q190581"
    let title: String
    let summary: String     // e.g. "2007 video game for Xbox 360"
}

/// Details for one game from Wikidata and Wikipedia.
struct GameInfo {
    var wikidataID: String
    var title: String
    var releaseDate: Date?
    var genres: [String] = []
    var developers: [String] = []
    var publishers: [String] = []
    var platforms: [String] = []
    var description: String?
    var imageURL: String?
}

/// Looks up game details on Wikipedia and Wikidata. Free, no account or key, covers console games too.
/// Only the game name is sent.
///
/// How a lookup works (3 requests per game):
/// 1. Wikipedia search: finds the article even for short names ("Smash"), abbreviations ("Halo CE")
///    or missing words ("Zelda Ocarina of Time"); also returns the intro text, image and Wikidata ID.
/// 2. Wikidata: checks which results are really games and reads date, genre, developer, publisher, platforms.
/// 3. Wikidata: turns those IDs into names.
/// Requests are spaced out and retried when Wikimedia says "too many requests".
enum GameInfoService {
    private static let userAgent = "IGArcade/1.13 (personal iOS game launcher)"
    /// "Video game" and close types (remakes, remasters, expansions…).
    private static let gameTypes: Set<String> = ["Q7889", "Q4393107", "Q65963104", "Q209163", "Q21125433", "Q1066707", "Q865493"]

    enum LookupError: Error { case busy, offline }

    // MARK: - Public

    /// Video games matching a name, best match first.
    static func search(_ name: String) async throws -> [GameInfoCandidate] {
        let pages = try await wikipediaSearch(name)
        guard !pages.isEmpty else { return [] }
        let entities = try await entities(pages.compactMap(\.wikidataID), props: "claims|descriptions")
        return pages.compactMap { page in
            guard let id = page.wikidataID, let entity = entities[id], isGame(entity) else { return nil }
            return GameInfoCandidate(id: id, title: page.title,
                                     summary: description(of: entity) ?? firstSentence(page.extract) ?? "Video game")
        }
    }

    /// The best match for a game in your library, or nil when nothing fits well enough.
    /// Throws `busy` / `offline` so the caller can try again later instead of giving up for a week.
    static func bestMatch(for name: String, platform: String = "") async throws -> GameInfo? {
        let pages = try await wikipediaSearch(name)
        guard !pages.isEmpty else { return nil }
        let entities = try await entities(pages.compactMap(\.wikidataID), props: "claims|descriptions")

        let wanted = tokens(expand(name))
        let platformKey = platform.trimmed.lowercased()
        var best: (page: WikiPage, entity: [String: Any], score: Double)?
        for (rank, page) in pages.enumerated() {
            guard let id = page.wikidataID, let entity = entities[id], isGame(entity) else { continue }
            let have = tokens(page.title)
            guard !wanted.isEmpty else { continue }
            let overlap = Double(wanted.intersection(have).count) / Double(wanted.count)
            var score = overlap * 10 - Double(rank)            // name match first, Wikipedia's order second
            if normalize(page.title) == normalize(expand(name)) { score += 5 }
            if !platformKey.isEmpty, (description(of: entity) ?? "").lowercased().contains(platformKey) { score += 2 }
            if overlap >= 0.5, score > (best?.score ?? -.infinity) { best = (page, entity, score) }
        }
        guard let best else { return nil }
        return try await details(entityID: best.page.wikidataID ?? "", entity: best.entity, page: best.page)
    }

    /// Full details for one Wikidata ID (used after picking a result yourself).
    static func info(for id: String) async throws -> GameInfo {
        let found = try await entities([id], props: "claims|labels|sitelinks", siteFilter: "enwiki")
        guard let entity = found[id] else { throw URLError(.badServerResponse) }
        var page: WikiPage?
        if let sitelinks = entity["sitelinks"] as? [String: Any],
           let enwiki = sitelinks["enwiki"] as? [String: Any],
           let title = enwiki["title"] as? String {
            page = try? await wikipediaPage(title: title)
        }
        let fallback = WikiPage(title: label(of: entity) ?? "", wikidataID: id, extract: nil, imageURL: nil)
        return try await details(entityID: id, entity: entity, page: page ?? fallback)
    }

    // MARK: - Steps

    private struct WikiPage {
        let title: String
        let wikidataID: String?
        let extract: String?
        let imageURL: String?
    }

    private static func wikipediaSearch(_ name: String) async throws -> [WikiPage] {
        let response = try await json("https://en.wikipedia.org/w/api.php", [
            "action": "query", "generator": "search", "gsrsearch": "\(expand(name)) video game",
            "gsrlimit": "6", "prop": "pageprops|extracts|pageimages", "ppprop": "wikibase_item",
            "exintro": "1", "explaintext": "1", "exlimit": "6", "piprop": "original", "pilicense": "any",
            "format": "json",
        ])
        let pages = ((response["query"] as? [String: Any])?["pages"] as? [String: [String: Any]]) ?? [:]
        return pages.values
            .sorted { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }
            .map(page(from:))
    }

    private static func wikipediaPage(title: String) async throws -> WikiPage? {
        let response = try await json("https://en.wikipedia.org/w/api.php", [
            "action": "query", "titles": title, "prop": "pageprops|extracts|pageimages", "ppprop": "wikibase_item",
            "exintro": "1", "explaintext": "1", "piprop": "original", "pilicense": "any", "redirects": "1",
            "format": "json",
        ])
        let pages = ((response["query"] as? [String: Any])?["pages"] as? [String: [String: Any]]) ?? [:]
        return pages.values.first.map(page(from:))
    }

    private static func page(from raw: [String: Any]) -> WikiPage {
        WikiPage(title: raw["title"] as? String ?? "",
                 wikidataID: (raw["pageprops"] as? [String: Any])?["wikibase_item"] as? String,
                 extract: raw["extract"] as? String,
                 imageURL: (raw["original"] as? [String: Any])?["source"] as? String)
    }

    private static func details(entityID: String, entity: [String: Any], page: WikiPage) async throws -> GameInfo {
        let claims = (entity["claims"] as? [String: Any]) ?? [:]
        let genreIDs = itemIDs(claims, "P136")
        let developerIDs = itemIDs(claims, "P178")
        let publisherIDs = itemIDs(claims, "P123")
        let platformIDs = itemIDs(claims, "P400")
        let names = try await labels(for: Array(Set(genreIDs + developerIDs + publisherIDs + platformIDs)))

        var result = GameInfo(wikidataID: entityID, title: page.title.isEmpty ? (label(of: entity) ?? "") : page.title)
        result.releaseDate = earliestDate(claims, "P577")
        result.genres = genreIDs.compactMap { names[$0] }.map(cleanGenre)
        result.developers = developerIDs.compactMap { names[$0] }
        result.publishers = publisherIDs.compactMap { names[$0] }
        result.platforms = platformIDs.compactMap { names[$0] }
        result.description = page.extract.flatMap { $0.trimmed.isEmpty ? nil : $0 }
        result.imageURL = page.imageURL
        return result
    }

    // MARK: - Store and video IDs

    /// Exact store pages and trailers Wikidata lists for a game, so no guessing by name is needed.
    struct StoreIDs {
        var steamAppIDs: [Int] = []
        var playStationConcepts: [String] = []
        var playStationProducts: [String] = []
        var youTubeVideos: [String] = []
        var isEmpty: Bool { steamAppIDs.isEmpty && playStationConcepts.isEmpty && playStationProducts.isEmpty && youTubeVideos.isEmpty }
    }

    static func storeIDs(for id: String) async -> StoreIDs {
        guard !id.isEmpty, let found = try? await entities([id], props: "claims"),
              let entity = found[id] else { return StoreIDs() }
        let claims = (entity["claims"] as? [String: Any]) ?? [:]
        var result = StoreIDs()
        result.steamAppIDs = stringValues(claims, "P1733").compactMap(Int.init)          // Steam application ID
        result.playStationConcepts = stringValues(claims, "P12332")                       // PlayStation Store concept ID
        result.playStationProducts = stringValues(claims, "P5944") + stringValues(claims, "P5971") // PS Store NA / EU
        result.youTubeVideos = stringValues(claims, "P1651")                              // YouTube video ID (trailers)
        return result
    }

    /// External IDs are plain strings in Wikidata.
    private static func stringValues(_ claims: [String: Any], _ property: String) -> [String] {
        ((claims[property] as? [[String: Any]]) ?? []).compactMap { statement in
            ((statement["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any])?["value"] as? String
        }
    }

    // MARK: - Wikidata helpers

    private static func entities(_ ids: [String], props: String, siteFilter: String? = nil) async throws -> [String: [String: Any]] {
        guard !ids.isEmpty else { return [:] }
        var query = ["action": "wbgetentities", "ids": ids.joined(separator: "|"), "props": props,
                     "languages": "en", "format": "json"]
        if let siteFilter { query["sitefilter"] = siteFilter }
        let response = try await json("https://www.wikidata.org/w/api.php", query)
        return (response["entities"] as? [String: [String: Any]]) ?? [:]
    }

    private static func labels(for ids: [String]) async throws -> [String: String] {
        var result: [String: String] = [:]
        for start in stride(from: 0, to: ids.count, by: 50) {
            let chunk = Array(ids[start..<min(start + 50, ids.count)])
            for (id, entity) in try await entities(chunk, props: "labels") {
                if let text = label(of: entity) { result[id] = text }
            }
        }
        return result
    }

    private static func isGame(_ entity: [String: Any]) -> Bool {
        let claims = (entity["claims"] as? [String: Any]) ?? [:]
        if !gameTypes.isDisjoint(with: itemIDs(claims, "P31")) { return true }
        let text = (description(of: entity) ?? "").lowercased()
        let notAGame = ["series", "soundtrack", "character", "franchise", "company", "console", "album"]
        return text.contains("video game") && !notAGame.contains(where: text.contains)
    }

    private static func label(of entity: [String: Any]) -> String? {
        ((entity["labels"] as? [String: Any])?["en"] as? [String: Any])?["value"] as? String
    }

    private static func description(of entity: [String: Any]) -> String? {
        ((entity["descriptions"] as? [String: Any])?["en"] as? [String: Any])?["value"] as? String
    }

    private static func statements(_ claims: [String: Any], _ property: String) -> [[String: Any]] {
        ((claims[property] as? [[String: Any]]) ?? []).compactMap { statement in
            ((statement["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any])?["value"] as? [String: Any]
        }
    }

    private static func itemIDs(_ claims: [String: Any], _ property: String) -> [String] {
        var seen = Set<String>()
        return statements(claims, property).compactMap { $0["id"] as? String }.filter { seen.insert($0).inserted }
    }

    /// Wikidata times look like "+2007-09-25T00:00:00Z"; month or day may be 00.
    private static func earliestDate(_ claims: [String: Any], _ property: String) -> Date? {
        let dates = statements(claims, property).compactMap { value -> Date? in
            guard let time = value["time"] as? String else { return nil }
            let parts = time.dropFirst().prefix(10).split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            var components = DateComponents()
            components.year = parts[0]
            components.month = max(parts[1], 1)
            components.day = max(parts[2], 1)
            components.hour = 12
            return Calendar(identifier: .gregorian).date(from: components)
        }
        return dates.min()
    }

    // MARK: - Names

    /// Common short names spelled out, so they match the full title.
    static func expand(_ name: String) -> String {
        var text = " " + name.lowercased() + " "
        let replacements = [
            " ce ": " combat evolved ", " oot ": " ocarina of time ", " botw ": " breath of the wild ",
            " totk ": " tears of the kingdom ", " mk8 ": " mario kart 8 ", " mk8dx ": " mario kart 8 deluxe ",
            " ssbu ": " super smash bros ultimate ", " smash ": " super smash bros ", " gta ": " grand theft auto ",
            " cod ": " call of duty ", " mcc ": " master chief collection ", " zelda ": " legend of zelda ",
            " pokemon ": " pokémon ",
        ]
        for (short, long) in replacements where text.contains(short) && !text.contains(long.trimmed) {
            text = text.replacingOccurrences(of: short, with: long)
        }
        return text.trimmed
    }

    private static let stopWords: Set<String> = ["the", "of", "a", "an", "and", "video", "game", "edition"]

    static func tokens(_ text: String) -> Set<String> {
        let parts = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !stopWords.contains($0) }
        return Set(parts)
    }

    private static func normalize(_ text: String) -> String {
        tokens(text).sorted().joined(separator: " ")
    }

    private static func firstSentence(_ text: String?) -> String? {
        guard let text, let end = text.firstIndex(of: ".") else { return nil }
        return String(text[...end])
    }

    private static func cleanGenre(_ label: String) -> String {
        let trimmed = label.replacingOccurrences(of: " video game", with: "")
            .replacingOccurrences(of: " game", with: "")
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
    }

    // MARK: - Network (spaced out, retried when busy)

    private actor Throttle {
        private var next = Date.distantPast
        /// Waits until at least `gap` seconds after the previous request.
        func wait(gap: TimeInterval) async {
            let now = Date()
            let start = max(now, next)
            next = start.addingTimeInterval(gap)
            let delay = start.timeIntervalSince(now)
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        }
    }

    private static let throttle = Throttle()

    private static func json(_ base: String, _ query: [String: String]) async throws -> [String: Any] {
        guard var components = URLComponents(string: base) else { throw URLError(.badURL) }
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        for attempt in 0..<4 {
            await throttle.wait(gap: 0.6)
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await URLSession.shared.data(for: request)
            } catch {
                throw LookupError.offline
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            if status == 429 || status == 503 {
                // Too many requests: wait (as long as asked, else 2, 4, 8 s) and try again.
                let asked = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                try? await Task.sleep(for: .seconds(min(asked ?? pow(2, Double(attempt + 1)), 20)))
                continue
            }
            return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        }
        throw LookupError.busy
    }
}
