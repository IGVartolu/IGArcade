import Foundation
import ImageIO

/// The Microsoft Store catalogue (Xbox games): 4K poster and hero art, 4K screenshots,
/// 1080p trailers (HLS), description, developer, publisher and release date.
/// Public data, no key needed; only the game name is sent.
enum XboxSource {
    struct Result {
        var productID: String
        var title: String
        var posterURL: String?       // tall, usually 1440 × 2160
        var heroURL: String?         // wide, usually 3840 × 2160
        var boxArtURL: String?       // square, usually 1080 × 1080
        var screenshots: [String] = []
        var trailerURL: String?
        var description: String?
        var developer: String?
        var publisher: String?
        var releaseDate: Date?
        var genre: String?
    }

    /// Extra words a store title may have and still be the same game.
    private static let allowedExtras: Set<String> = [
        "edition", "standard", "deluxe", "ultimate", "complete", "definitive", "remastered", "anniversary",
        "campaign", "xbox", "one", "series", "x", "s", "pc", "windows", "10", "hd", "collection", "game",
    ]

    static func lookup(name: String) async -> Result? {
        guard var search = URLComponents(string: "https://displaycatalog.mp.microsoft.com/v7.0/productFamilies/autosuggest") else { return nil }
        search.queryItems = [
            URLQueryItem(name: "market", value: "US"),
            URLQueryItem(name: "languages", value: "en-US"),
            URLQueryItem(name: "query", value: name),
            URLQueryItem(name: "productFamilyNames", value: "Games"),
        ]
        guard let url = search.url, let json = await getJSON(url),
              let results = json["Results"] as? [[String: Any]] else { return nil }

        let wanted = GameInfoService.tokens(GameInfoService.expand(name))
        guard !wanted.isEmpty else { return nil }
        let products = results.flatMap { ($0["Products"] as? [[String: Any]]) ?? [] }
        // Same game only: every word you typed is in the store title, and anything extra is an edition word.
        let ranked = products.compactMap { product -> (id: String, title: String, extra: Int)? in
            guard let id = product["ProductId"] as? String, let title = product["Title"] as? String else { return nil }
            let have = GameInfoService.tokens(title)
            guard wanted.isSubset(of: have), have.subtracting(wanted).isSubset(of: allowedExtras) else { return nil }
            return (id, title, have.subtracting(wanted).count)
        }
        guard let best = ranked.min(by: { $0.extra < $1.extra }) else { return nil }

        guard let detailsURL = URL(string: "https://displaycatalog.mp.microsoft.com/v7.0/products?bigIds=\(best.id)&market=US&languages=en-US"),
              let details = await getJSON(detailsURL),
              let product = (details["Products"] as? [[String: Any]])?.first,
              let localized = (product["LocalizedProperties"] as? [[String: Any]])?.first else { return nil }

        var result = Result(productID: best.id, title: localized["ProductTitle"] as? String ?? best.title)
        let images = (localized["Images"] as? [[String: Any]]) ?? []
        func image(_ purpose: String) -> String? {
            images.filter { ($0["ImagePurpose"] as? String) == purpose }
                .max { ($0["Width"] as? Int ?? 0) < ($1["Width"] as? Int ?? 0) }
                .flatMap { $0["Uri"] as? String }
                .map(fullURL)
        }
        result.posterURL = image("Poster")
        result.heroURL = image("SuperHeroArt") ?? image("TitledHeroArt")
        result.boxArtURL = image("BoxArt")
        result.screenshots = Array(images.filter { ($0["ImagePurpose"] as? String) == "Screenshot" }
            .compactMap { $0["Uri"] as? String }.map(fullURL).prefix(10))

        let videos = (localized["CMSVideos"] as? [[String: Any]]) ?? []
        let trailer = videos.first { ($0["VideoPurpose"] as? String)?.lowercased() == "herotrailer" } ?? videos.first
        result.trailerURL = trailer?["HLS"] as? String

        result.description = (localized["ShortDescription"] as? String).flatMap { $0.trimmed.isEmpty ? nil : $0 }
            ?? (localized["ProductDescription"] as? String)
        result.developer = (localized["DeveloperName"] as? String).flatMap { $0.trimmed.isEmpty ? nil : $0 }
        result.publisher = (localized["PublisherName"] as? String).flatMap { $0.trimmed.isEmpty ? nil : $0 }
        if let market = (product["MarketProperties"] as? [[String: Any]])?.first,
           let text = market["OriginalReleaseDate"] as? String {
            result.releaseDate = ISO8601DateFormatter().date(from: text)
        }
        if let properties = product["Properties"] as? [String: Any] {
            result.genre = properties["Category"] as? String
        }
        return result
    }

    private static func fullURL(_ text: String) -> String {
        text.hasPrefix("//") ? "https:" + text : text
    }

    private static func getJSON(_ url: URL) async -> [String: Any]? {
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

/// Only sharp pictures: covers need a long side of at least 800 px, backgrounds a width of at least 1600 px.
enum ImageQuality {
    static let minimumCover: CGFloat = 800
    static let minimumBackground: CGFloat = 1600

    static func pixelSize(of data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
        return CGSize(width: width, height: height)
    }

    static func isSharpCover(_ size: CGSize) -> Bool { max(size.width, size.height) >= minimumCover }
    static func isSharpBackground(_ size: CGSize) -> Bool { size.width >= minimumBackground && size.width > size.height }

    /// "4K", "2K", "HD" or the size in pixels for smaller images.
    static func label(for size: CGSize) -> String {
        let long = max(size.width, size.height)
        if long >= 3200 { return "4K" }
        if long >= 2200 { return "2K" }
        if long >= 1600 { return "HD" }
        return "\(Int(size.width))×\(Int(size.height))"
    }

    /// Downloads the candidates in order and returns the first sharp one.
    static func firstSharp(_ urls: [String], background: Bool, limit: Int = 6) async -> Data? {
        var seen = Set<String>()
        for url in urls where seen.insert(url).inserted {
            guard seen.count <= limit else { break }
            guard let data = await ArtworkFinder.download(url), let size = pixelSize(of: data) else { continue }
            if background ? isSharpBackground(size) : isSharpCover(size) { return data }
        }
        return nil
    }
}
