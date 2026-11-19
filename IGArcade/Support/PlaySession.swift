import Foundation

/// Measures play time: a timestamp is saved at launch, and when IG Arcade is active again
/// (after having left the screen) the time since launch is added to the game.
/// Kept in UserDefaults, so it still counts when iOS closed IG Arcade while you were playing.
enum PlaySession {
    private static let gameKey = "playSession.game"
    private static let launchedKey = "playSession.launchedAt"
    private static let awayKey = "playSession.away"
    /// Longer than this is probably IG Arcade left in the background, not one play session.
    private static let maximum: TimeInterval = 8 * 3600

    static func started(_ game: Game) {
        let defaults = UserDefaults.standard
        defaults.set(game.uuid.uuidString, forKey: gameKey)
        defaults.set(Date(), forKey: launchedKey)
        defaults.set(false, forKey: awayKey)
    }

    /// IG Arcade left the screen (inactive or background) while a game was starting.
    static func markAway() {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: gameKey) != nil else { return }
        defaults.set(true, forKey: awayKey)
    }

    /// The game didn't open (IG Arcade never left the screen).
    static func cancel() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: awayKey) else { return }
        clear()
    }

    /// IG Arcade is active again: which game was played and for how long.
    static func finish() -> (game: UUID, seconds: TimeInterval)? {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: awayKey),
              let raw = defaults.string(forKey: gameKey), let id = UUID(uuidString: raw),
              let launched = defaults.object(forKey: launchedKey) as? Date else { return nil }
        clear()
        let seconds = Date().timeIntervalSince(launched)
        guard seconds >= 10 else { return nil }
        return (id, min(seconds, maximum))
    }

    private static func clear() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: gameKey)
        defaults.removeObject(forKey: launchedKey)
        defaults.removeObject(forKey: awayKey)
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

extension Date {
    /// "14 hours ago", "yesterday", "19 years ago": the one date style used everywhere.
    var relativeText: String { formatted(.relative(presentation: .named)) }
}

extension Int {
    /// 1.counted("game") → "1 game", 3.counted("game") → "3 games".
    func counted(_ noun: String, plural: String? = nil) -> String {
        "\(self) \(self == 1 ? noun : (plural ?? noun + "s"))"
    }
}
