import Foundation

/// Sound when you move between games.
enum NavSound: String, CaseIterable, Identifiable {
    case thock, click, bubble, blip
    var id: String { rawValue }
    var title: String {
        switch self {
        case .thock: return "Soft thock"
        case .click: return "Crisp click"
        case .bubble: return "Bubble"
        case .blip: return "Arcade blip"
        }
    }
}

/// Sound when a game starts.
enum LaunchSound: String, CaseIterable, Identifiable {
    case whoosh, powerUp, chime
    var id: String { rawValue }
    var title: String {
        switch self {
        case .whoosh: return "Whoosh"
        case .powerUp: return "Power-up"
        case .chime: return "Bright chime"
        }
    }
}

/// Sound with the opening animation.
enum StartupSound: String, CaseIterable, Identifiable {
    case chime, arcade, boom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .chime: return "Soft chime"
        case .arcade: return "8-bit arcade"
        case .boom: return "Deep boom"
        }
    }
}

/// Background sound while IG Arcade is open.
enum AmbientTone: String, CaseIterable, Identifiable {
    case warmPad, spaceDrone, rain
    var id: String { rawValue }
    var title: String {
        switch self {
        case .warmPad: return "Warm pad"
        case .spaceDrone: return "Space drone"
        case .rain: return "Soft rain"
        }
    }
}

/// Moving effect drawn over the background.
enum EffectStyle: String, CaseIterable, Identifiable {
    case particles, snow, stars, embers, rain
    var id: String { rawValue }
    var title: String {
        switch self {
        case .particles: return "Light particles"
        case .snow: return "Snow"
        case .stars: return "Twinkling stars"
        case .embers: return "Embers"
        case .rain: return "Soft rain"
        }
    }
}
