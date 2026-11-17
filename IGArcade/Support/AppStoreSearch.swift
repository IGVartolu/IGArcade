import Foundation

/// One app from Apple's public iTunes Search API.
struct AppStoreApp: Decodable, Identifiable, Equatable {
    let trackId: Int
    let trackName: String
    let bundleId: String
    let sellerName: String?
    let artworkUrl100: String?
    let artworkUrl512: String?
    let screenshotUrls: [String]?
    let ipadScreenshotUrls: [String]?

    var id: Int { trackId }

    /// Prefers iPad screenshots, which are usually landscape.
    var bestScreenshot: String? {
        ipadScreenshotUrls?.first ?? screenshotUrls?.first
    }
}

enum AppStoreSearch {
    private struct Response: Decodable {
        let results: [AppStoreApp]
    }

    /// Only the search term is sent to Apple.
    static func search(_ term: String) async throws -> [AppStoreApp] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        let country = Locale.current.region?.identifier.lowercased() ?? "us"
        components.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "entity", value: "software"),
            URLQueryItem(name: "limit", value: "10"),
            URLQueryItem(name: "country", value: country),
        ]
        guard let url = components.url else { return [] }
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode(Response.self, from: data).results
    }

    static func download(_ urlString: String?) async -> Data? {
        guard let urlString, let url = URL(string: urlString) else { return nil }
        return try? await URLSession.shared.data(from: url).0
    }
}
