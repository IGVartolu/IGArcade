import Foundation

/// Nintendo's own eShop catalogue (Europe): description, release date, publisher, genre,
/// PEGI rating and official artwork for Nintendo Switch and Switch 2 games. Public, no key needed;
/// only the game name is sent.
enum NintendoSource {
    struct Result {
        var title: String
        var system: String
        var releaseDate: Date?
        var publisher: String?
        var genres: [String] = []
        var description: String?
        var ageRating: String?
        var squareImageURL: String?
        var wideImageURL: String?
    }

    /// Extra words an eShop title may have and still be the same game.
    private static let allowedExtras: Set<String> = [
        "deluxe", "nintendo", "switch", "2", "edition", "complete", "hd", "remastered", "definitive", "ultimate",
    ]

    /// Best Switch / Switch 2 match for a name; prefers the platform set on the game.
    static func lookup(name: String, platform: String) async -> Result? {
        guard var components = URLComponents(string: "https://searching.nintendo-europe.com/en/select") else { return nil }
        components.queryItems = [
            URLQueryItem(name: "q", value: GameInfoService.expand(name)),
            URLQueryItem(name: "fq", value: "type:GAME"),
            URLQueryItem(name: "rows", value: "10"),
            URLQueryItem(name: "wt", value: "json"),
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("IGArcade/1.16 (personal iOS game launcher)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let docs = (json["response"] as? [String: Any])?["docs"] as? [[String: Any]] else { return nil }

        let wanted = GameInfoService.tokens(GameInfoService.expand(name))
        guard !wanted.isEmpty else { return nil }
        let wantsSwitch2 = Platforms.key(platform).contains("switch 2")

        var best: (doc: [String: Any], system: String, score: Int)?
        for (rank, doc) in docs.enumerated() {
            guard let title = doc["title"] as? String else { continue }
            let systems = (doc["system_names_txt"] as? [String]) ?? []
            guard let system = systems.first(where: { $0.lowercased().contains("switch") }) else { continue }
            let have = GameInfoService.tokens(title)
            guard wanted.isSubset(of: have), have.subtracting(wanted).isSubset(of: allowedExtras) else { continue }
            var score = 10 - rank
            if have == wanted { score += 5 }
            if wantsSwitch2 == system.lowercased().contains("switch 2") { score += 3 }
            if score > (best?.score ?? Int.min) { best = (doc, system, score) }
        }
        guard let best else { return nil }
        let doc = best.doc

        var result = Result(title: doc["title"] as? String ?? name, system: best.system)
        if let dates = doc["dates_released_dts"] as? [String], let first = dates.first {
            result.releaseDate = ISO8601DateFormatter().date(from: first)
        }
        result.publisher = doc["publisher"] as? String
        result.genres = (doc["pretty_game_categories_txt"] as? [String]) ?? []
        result.description = (doc["product_catalog_description_s"] as? String) ?? (doc["excerpt"] as? String)
        if let age = doc["age_rating_value"] { result.ageRating = "PEGI \(age)" }
        result.squareImageURL = fullURL(doc["image_url_sq_s"] as? String)
        result.wideImageURL = fullURL((doc["image_url_h16x9_s"] as? String) ?? (doc["image_url_h2x1_s"] as? String))
        return result
    }

    private static func fullURL(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text.hasPrefix("//") ? "https:" + text : text
    }
}
