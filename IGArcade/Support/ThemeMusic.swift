import Foundation
import AVFoundation

/// One theme song found online: an official 30-second preview from Apple Music or Deezer.
struct ThemeCandidate: Identifiable, Hashable {
    let source: String      // "Apple Music" or "Deezer"
    let track: String
    let album: String
    let url: String
    var id: String { url }
    var label: String { "\(track) · \(album)" }
}

/// Finds a game's theme song in its soundtrack album on Apple Music and Deezer.
/// Both offer free official 30-second previews without a key; only the game name is sent.
enum ThemeSearch {
    /// Words a soundtrack album may have besides the game's name.
    private static let albumWords: Set<String> = [
        "original", "soundtrack", "ost", "game", "video", "music", "from", "the", "score", "official",
        "vol", "volume", "complete", "edition", "deluxe", "selections", "sound", "track", "anniversary", "collection",
    ]

    /// Best theme song first. `limit` caps the list for the editor.
    static func find(name: String, limit: Int = 8) async -> [ThemeCandidate] {
        let wanted = GameInfoService.tokens(GameInfoService.expand(name))
        guard !wanted.isEmpty else { return [] }
        var result: [ThemeCandidate] = []
        result += await appleMusic(name: name, wanted: wanted)
        if result.count < limit { result += await deezer(name: name, wanted: wanted) }
        var seen = Set<String>()
        return Array(result.filter { seen.insert($0.track.lowercased() + $0.source).inserted }.prefix(limit))
    }

    /// How well an album title fits the game: nil if it's another game or album, lower is better.
    private static func albumScore(_ title: String, wanted: Set<String>) -> Int? {
        let have = GameInfoService.tokens(title)
        guard wanted.isSubset(of: have) else { return nil }
        let extra = have.subtracting(wanted)
        // Another number means another game ("Halo 3" is not "Halo 2").
        if extra.contains(where: { Int($0) != nil && $0.count < 3 }) { return nil }
        let unknown = extra.subtracting(albumWords).count
        let isSoundtrack = have.contains("soundtrack") || have.contains("ost") || have.contains("original")
        return unknown * 2 + (isSoundtrack ? 0 : 3)
    }

    /// Main theme first, then tracks named after the game, then the album's first tracks.
    private static func trackScore(_ track: String, number: Int, wanted: Set<String>) -> Int {
        let text = track.lowercased()
        if text.contains("main theme") || text.contains("title theme") || text.contains("opening") { return 0 }
        if text.contains("theme") { return 1 }
        if wanted.isSubset(of: GameInfoService.tokens(track)) { return 2 }
        return 3 + number
    }

    private static func appleMusic(name: String, wanted: Set<String>) async -> [ThemeCandidate] {
        guard var search = URLComponents(string: "https://itunes.apple.com/search") else { return [] }
        search.queryItems = [URLQueryItem(name: "term", value: "\(name) soundtrack"), URLQueryItem(name: "media", value: "music"),
                             URLQueryItem(name: "entity", value: "album"), URLQueryItem(name: "limit", value: "15")]
        guard let url = search.url, let json = await TrailerFinder.json(url),
              let albums = json["results"] as? [[String: Any]] else { return [] }
        let ranked = albums.compactMap { album -> (id: Int, title: String, score: Int)? in
            guard let id = album["collectionId"] as? Int, let title = album["collectionName"] as? String,
                  let score = albumScore(title, wanted: wanted) else { return nil }
            return (id, title, score)
        }.sorted { $0.score < $1.score }
        var result: [ThemeCandidate] = []
        for album in ranked.prefix(2) {
            guard let lookup = URL(string: "https://itunes.apple.com/lookup?id=\(album.id)&entity=song&limit=60"),
                  let json = await TrailerFinder.json(lookup),
                  let items = json["results"] as? [[String: Any]] else { continue }
            let tracks = items.compactMap { item -> (track: String, url: String, score: Int)? in
                guard (item["wrapperType"] as? String) == "track", let track = item["trackName"] as? String,
                      let preview = item["previewUrl"] as? String else { return nil }
                return (track, preview, trackScore(track, number: item["trackNumber"] as? Int ?? 99, wanted: wanted))
            }.sorted { $0.score < $1.score }
            result += tracks.prefix(4).map { ThemeCandidate(source: "Apple Music", track: $0.track, album: album.title, url: $0.url) }
        }
        return result
    }

    private static func deezer(name: String, wanted: Set<String>) async -> [ThemeCandidate] {
        guard var search = URLComponents(string: "https://api.deezer.com/search/album") else { return [] }
        search.queryItems = [URLQueryItem(name: "q", value: "\(name) soundtrack"), URLQueryItem(name: "limit", value: "15")]
        guard let url = search.url, let json = await TrailerFinder.json(url),
              let albums = json["data"] as? [[String: Any]] else { return [] }
        let ranked = albums.compactMap { album -> (id: Int, title: String, score: Int)? in
            guard let id = album["id"] as? Int, let title = album["title"] as? String,
                  let score = albumScore(title, wanted: wanted) else { return nil }
            return (id, title, score)
        }.sorted { $0.score < $1.score }
        var result: [ThemeCandidate] = []
        for album in ranked.prefix(2) {
            guard let lookup = URL(string: "https://api.deezer.com/album/\(album.id)/tracks?limit=60"),
                  let json = await TrailerFinder.json(lookup),
                  let items = json["data"] as? [[String: Any]] else { continue }
            let tracks = items.enumerated().compactMap { index, item -> (track: String, url: String, score: Int)? in
                guard let track = item["title"] as? String, let preview = item["preview"] as? String, !preview.isEmpty else { return nil }
                return (track, preview, trackScore(track, number: index + 1, wanted: wanted))
            }.sorted { $0.score < $1.score }
            result += tracks.prefix(4).map { ThemeCandidate(source: "Deezer", track: $0.track, album: album.title, url: $0.url) }
        }
        return result
    }
}

/// Plays the selected game's theme song on a loop, fading in and out.
/// Never at the same time as a trailer: a trailer starting stops the theme.
@MainActor
final class ThemePlayer {
    static let shared = ThemePlayer()

    private let player = AVPlayer()
    private var loopObserver: NSObjectProtocol?
    private var pending: Task<Void, Never>?
    private var fadeTimer: Timer?
    private var currentURL: URL?
    private(set) var currentGameID: UUID?

    private init() {
        player.automaticallyWaitsToMinimizeStalling = true
        loopObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil,
                                                              queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let item = note.object as? AVPlayerItem, item === self.player.currentItem else { return }
                self.player.seek(to: .zero)
                self.player.play()
            }
        }
    }

    private var volume: Float {
        Float(UserDefaults.standard.object(forKey: AppSettings.themeVolume) as? Double ?? 0.6)
    }

    private var enabled: Bool {
        UserDefaults.standard.bool(forKey: AppSettings.themeSongs) && !AppSettings.isLowPower
    }

    /// A game was selected on the home screen. `trailerWillPlay` keeps the theme quiet for games whose trailer plays.
    func select(_ game: Game?, trailerWillPlay: Bool) {
        pending?.cancel()
        guard enabled, let game, !trailerWillPlay else {
            stop()
            return
        }
        if currentGameID == game.uuid, player.rate != 0 { return }
        let gameID = game.uuid
        pending = Task { [weak self] in
            // Wait until scrolling settles, so passing covers doesn't start every song.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let self else { return }
            let url = await self.resolve(game)
            guard !Task.isCancelled else { return }
            if let url { self.start(url, for: gameID) } else { self.stop() }
        }
    }

    /// Own song, else the saved online one, else a new search (saved, also when nothing is found).
    private func resolve(_ game: Game) async -> URL? {
        if let url = game.themeSongURL { return url }
        let searchOn = UserDefaults.standard.object(forKey: AppSettings.themeSearch) as? Bool ?? true
        guard searchOn, game.themeURL.isEmpty, game.localThemeName.isEmpty else { return nil }
        let name = game.name
        if let best = await ThemeSearch.find(name: name, limit: 1).first {
            game.themeURL = best.url
            game.themeTitle = "\(best.source): \(best.label)"
        } else {
            game.themeURL = "-"
        }
        try? game.modelContext?.save()
        return game.themeSongURL
    }

    /// Plays a song straight away (the editor's preview button).
    func preview(_ url: URL) {
        pending?.cancel()
        start(url, for: nil)
    }

    var isPlaying: Bool { player.rate != 0 }

    private func start(_ url: URL, for gameID: UUID?) {
        PreviewPlayer.shared.stop()
        currentGameID = gameID
        if currentURL != url {
            currentURL = url
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
        }
        player.volume = 0
        player.play()
        fade(to: volume, duration: 1.5, thenPause: false)
    }

    func stop() {
        pending?.cancel()
        currentGameID = nil
        guard player.rate != 0 else { return }
        fade(to: 0, duration: 0.6, thenPause: true)
    }

    private func fade(to target: Float, duration: Double, thenPause: Bool) {
        fadeTimer?.invalidate()
        let start = player.volume
        let began = Date()
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                let progress = Float(min(1, Date().timeIntervalSince(began) / duration))
                self.player.volume = start + (target - start) * progress
                if progress >= 1 {
                    timer.invalidate()
                    if thenPause {
                        self.player.pause()
                        self.player.replaceCurrentItem(with: nil)
                        self.currentURL = nil
                    }
                }
            }
        }
    }
}
