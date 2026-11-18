import Foundation

/// A video game found on Wikidata.
struct GameInfoCandidate: Identifiable, Hashable {
    let id: String          // Wikidata ID, e.g. "Q190581"
    let title: String
    let summary: String     // e.g. "2007 video game"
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

/// Looks up game details on Wikidata and Wikipedia. Free and without an account or key,
/// and it covers console games too. Only the game name is sent.
enum GameInfoService {
    private static let userAgent = "IGArcade/1.7 (personal iOS game launcher)"
    private static let videoGame = "Q7889"

    // MARK: - Search

    /// Video games whose name matches, best match first.
    static func search(_ name: String) async throws -> [GameInfoCandidate] {
        let found = try await json("https://www.wikidata.org/w/api.php", [
            "action": "wbsearchentities", "search": name, "language": "en",
            "type": "item", "limit": "15", "format": "json",
        ])
        let hits = (found["search"] as? [[String: Any]]) ?? []
        let ids = hits.compactMap { $0["id"] as? String }
        guard !ids.isEmpty else { return [] }

        let entities = try await entities(ids, props: "claims|labels|descriptions")
        return ids.compactMap { id in
            guard let entity = entities[id], isVideoGame(entity) else { return nil }
            return GameInfoCandidate(id: id,
                                     title: label(of: entity) ?? id,
                                     summary: description(of: entity) ?? "Video game")
        }
    }

    /// The one clear match for a name (same title, a video game), or nil when unsure.
    static func bestMatch(for name: String) async -> GameInfo? {
        guard let candidates = try? await search(name) else { return nil }
        let exact = candidates.filter { normalize($0.title) == normalize(name) }
        guard let pick = exact.first ?? (candidates.count == 1 ? candidates.first : nil) else { return nil }
        return try? await info(for: pick.id)
    }

    // MARK: - Details

    static func info(for id: String) async throws -> GameInfo {
        let entities = try await entities([id], props: "claims|labels|sitelinks", siteFilter: "enwiki")
        guard let entity = entities[id] else { throw URLError(.badServerResponse) }
        let claims = (entity["claims"] as? [String: Any]) ?? [:]

        let genreIDs = itemIDs(claims, "P136")
        let developerIDs = itemIDs(claims, "P178")
        let publisherIDs = itemIDs(claims, "P123")
        let platformIDs = itemIDs(claims, "P400")
        let labels = try await labels(for: Array(Set(genreIDs + developerIDs + publisherIDs + platformIDs)))

        var result = GameInfo(wikidataID: id, title: label(of: entity) ?? "")
        result.releaseDate = earliestDate(claims, "P577")
        result.genres = genreIDs.compactMap { labels[$0] }.map(cleanGenre)
        result.developers = developerIDs.compactMap { labels[$0] }
        result.publishers = publisherIDs.compactMap { labels[$0] }
        result.platforms = platformIDs.compactMap { labels[$0] }

        if let sitelinks = entity["sitelinks"] as? [String: Any],
           let enwiki = sitelinks["enwiki"] as? [String: Any],
           let title = enwiki["title"] as? String {
            let encoded = title.replacingOccurrences(of: " ", with: "_")
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title
            if let summary = try? await json("https://en.wikipedia.org/api/rest_v1/page/summary/\(encoded)", [:]) {
                result.description = summary["extract"] as? String
                let image = (summary["originalimage"] as? [String: Any]) ?? (summary["thumbnail"] as? [String: Any])
                result.imageURL = image?["source"] as? String
            }
        }
        return result
    }

    // MARK: - Wikidata helpers

    private static func entities(_ ids: [String], props: String, siteFilter: String? = nil) async throws -> [String: [String: Any]] {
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
            let found = try await entities(chunk, props: "labels")
            for (id, entity) in found {
                if let text = label(of: entity) { result[id] = text }
            }
        }
        return result
    }

    private static func isVideoGame(_ entity: [String: Any]) -> Bool {
        let claims = (entity["claims"] as? [String: Any]) ?? [:]
        return itemIDs(claims, "P31").contains(videoGame)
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

    private static func cleanGenre(_ label: String) -> String {
        let trimmed = label.replacingOccurrences(of: " video game", with: "")
            .replacingOccurrences(of: " game", with: "")
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func json(_ base: String, _ query: [String: String]) async throws -> [String: Any] {
        guard var components = URLComponents(string: base) else { throw URLError(.badURL) }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        let (data, _) = try await URLSession.shared.data(for: request)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }
}
