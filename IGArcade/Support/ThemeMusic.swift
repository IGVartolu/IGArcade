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

    /// Which part of a song plays and how loud, chosen per game in Edit → Music.
    struct Part: Equatable {
        var start: Double = 0
        /// 0 means to the end of the song.
        var end: Double = 0
        /// On top of the theme song volume in Settings.
        var gain: Double = 1
    }

    private let player = AVPlayer()
    private var loopObserver: NSObjectProtocol?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var pending: Task<Void, Never>?
    private var fadeTimer: Timer?
    private var currentURL: URL?
    private var part = Part()
    private var firstStart: Double?
    private var isStopping = false
    private var loopFading = false
    private(set) var currentGameID: UUID?

    private init() {
        player.automaticallyWaitsToMinimizeStalling = true
        loopObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil,
                                                              queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let item = note.object as? AVPlayerItem, item === self.player.currentItem,
                      !self.isStopping else { return }
                self.restartLoop()
            }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                self?.checkLoopEnd(time.seconds)
            }
        }
    }

    private var settingsVolume: Double {
        UserDefaults.standard.object(forKey: AppSettings.themeVolume) as? Double ?? 0.6
    }

    private var targetVolume: Float {
        Float(min(1, max(0, settingsVolume * part.gain)))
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
        if currentGameID == game.uuid, player.rate != 0, !isStopping { return }
        let gameID = game.uuid
        pending = Task { [weak self] in
            // Wait until scrolling settles, so passing covers doesn't start every song.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let self else { return }
            let url = await self.resolve(game)
            guard !Task.isCancelled else { return }
            let part = Part(start: game.themeStart, end: game.themeEnd, gain: game.themeGain)
            if let url { self.start(url, part: part, from: nil, for: gameID) } else { self.stop() }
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

    /// Plays a song straight away (the editor's listen buttons). `from` only sets where the first play begins.
    func preview(_ url: URL, part: Part = Part(), from: Double? = nil) {
        pending?.cancel()
        start(url, part: part, from: from, for: nil)
    }

    /// The editor's volume slider, heard straight away.
    func setGain(_ gain: Double) {
        part.gain = gain
        guard player.rate != 0, !isStopping, !loopFading else { return }
        fadeTimer?.invalidate()
        player.volume = targetVolume
    }

    var isPlaying: Bool { player.rate != 0 && !isStopping }

    private func start(_ url: URL, part: Part, from: Double?, for gameID: UUID?) {
        PreviewPlayer.shared.stop()
        isStopping = false
        loopFading = false
        currentGameID = gameID
        self.part = part
        firstStart = from
        fadeTimer?.invalidate()
        player.pause()
        player.volume = 0
        let item: AVPlayerItem
        if currentURL == url, let current = player.currentItem {
            item = current
        } else {
            currentURL = url
            item = AVPlayerItem(url: url)
            player.replaceCurrentItem(with: item)
        }
        item.forwardPlaybackEndTime = part.end > part.start + 1
            ? CMTime(seconds: part.end, preferredTimescale: 600) : .invalid
        statusObservation = nil
        if item.status == .readyToPlay {
            begin()
        } else {
            statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
                guard item.status == .readyToPlay else { return }
                Task { @MainActor in
                    guard let self, self.player.currentItem === item, self.statusObservation != nil else { return }
                    self.begin()
                }
            }
        }
    }

    /// The song is loaded: jump to the chosen start and fade in.
    private func begin() {
        statusObservation = nil
        guard !isStopping else { return }
        var position = firstStart ?? part.start
        firstStart = nil
        // A start past the end of the song (a 30-second preview) plays its last 10 seconds instead.
        if let duration = player.currentItem?.duration.seconds, duration.isFinite, position >= duration - 1 {
            position = max(0, duration - 10)
        }
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
        fade(to: targetVolume, duration: 1.5)
    }

    private var endTime: Double? {
        if part.end > part.start + 1 { return part.end }
        guard let duration = player.currentItem?.duration.seconds, duration.isFinite, duration > 0 else { return nil }
        return duration
    }

    /// Fades out just before the end of the part, so the loop doesn't cut.
    private func checkLoopEnd(_ seconds: Double) {
        guard !isStopping, !loopFading, player.rate != 0, seconds.isFinite, let end = endTime else { return }
        if seconds >= end - 0.7 {
            loopFading = true
            fade(to: 0, duration: 0.6)
        }
    }

    private func restartLoop() {
        loopFading = false
        player.volume = 0
        var position = part.start
        if let duration = player.currentItem?.duration.seconds, duration.isFinite, position >= duration - 1 {
            position = max(0, duration - 10)
        }
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
        fade(to: targetVolume, duration: 1.0)
    }

    func stop() {
        pending?.cancel()
        currentGameID = nil
        isStopping = true
        statusObservation = nil
        guard player.rate != 0 else {
            fadeTimer?.invalidate()
            player.pause()
            player.replaceCurrentItem(with: nil)
            currentURL = nil
            return
        }
        fade(to: 0, duration: 0.6) { [weak self] in
            guard let self, self.isStopping else { return }
            self.player.pause()
            self.player.replaceCurrentItem(with: nil)
            self.currentURL = nil
        }
    }

    private func fade(to target: Float, duration: Double, then completion: (@MainActor () -> Void)? = nil) {
        fadeTimer?.invalidate()
        let from = player.volume
        let began = Date()
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                let progress = Float(min(1, Date().timeIntervalSince(began) / duration))
                self.player.volume = from + (target - from) * progress
                if progress >= 1 {
                    timer.invalidate()
                    completion?()
                }
            }
        }
    }
}
