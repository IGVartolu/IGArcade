import Foundation

/// Measures play time: from the moment IG Arcade goes to the background after launching a game
/// until you come back to IG Arcade. Kept in UserDefaults, so it still counts when iOS closed
/// IG Arcade while you were playing.
enum PlaySession {
    private static let gameKey = "playSession.game"
    private static let leftKey = "playSession.leftAt"
    /// Longer than this is probably IG Arcade left in the background, not one play session.
    private static let maximum: TimeInterval = 8 * 3600

    static func started(_ game: Game) {
        let defaults = UserDefaults.standard
        defaults.set(game.uuid.uuidString, forKey: gameKey)
        defaults.removeObject(forKey: leftKey)
    }

    /// The game didn't open (IG Arcade stayed on screen).
    static func cancel() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: leftKey) == nil else { return }
        defaults.removeObject(forKey: gameKey)
    }

    static func appWentToBackground() {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: gameKey) != nil, defaults.object(forKey: leftKey) == nil else { return }
        defaults.set(Date(), forKey: leftKey)
    }

    /// When IG Arcade is back: which game was played and for how long.
    static func finish() -> (game: UUID, seconds: TimeInterval)? {
        let defaults = UserDefaults.standard
        guard let raw = defaults.string(forKey: gameKey), let id = UUID(uuidString: raw),
              let left = defaults.object(forKey: leftKey) as? Date else { return nil }
        defaults.removeObject(forKey: gameKey)
        defaults.removeObject(forKey: leftKey)
        let seconds = Date().timeIntervalSince(left)
        guard seconds >= 15 else { return nil }
        return (id, min(seconds, maximum))
    }
}

extension Game {
    /// "3h 20m", "45m" or "Not yet".
    var playTimeText: String { Game.durationText(playSeconds) }

    static func durationText(_ seconds: Double) -> String {
        guard seconds >= 60 else { return seconds > 0 ? "< 1m" : "Not yet" }
        let minutes = Int(seconds / 60)
        let hours = minutes / 60
        return hours > 0 ? "\(hours)h \(minutes % 60)m" : "\(minutes)m"
    }
}
