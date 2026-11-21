import SwiftUI

/// UserDefaults keys used with @AppStorage, in one place.
enum AppSettings {
    static let layoutMode = "layoutMode"
    static let backgroundStyle = "backgroundStyle"
    static let showControllerHints = "showControllerHints"
    static let directLaunch = "directLaunch"
    /// Play trailers automatically when a game is selected (off by default since 1.4).
    static let autoPreviews = "autoTrailers"
    static let ambientEffects = "ambientEffects"
    static let ambientSounds = "ambientSounds"
    static let animationIntensity = "animationIntensity"
    static let autoMedia = "autoMedia"
    static let gameOfTheDay = "gameOfTheDay"
    static let tapOpensDetails = "tapOpensDetails"
    static let bootAnimation = "bootAnimation"
    static let previewSound = "previewSound"
    static let videoPosition = "videoPosition"
    static let platformBadges = "platformBadges"
    static let navigationSounds = "navigationSounds"
    static let startupSound = "startupSound"
    static let detailLayout = "detailLayout"
    static let navSoundStyle = "navSoundStyle"
    static let launchSoundStyle = "launchSoundStyle"
    static let startupSoundStyle = "startupSoundStyle"
    static let ambientToneStyle = "ambientToneStyle"
    static let effectStyle = "effectStyle"
    static let previewVolume = "previewVolume"
    static let sourceWikipedia = "sourceWikipedia"
    static let sourceSteam = "sourceSteam"
    static let sourceRetro = "sourceRetro"
    static let sourceAppStore = "sourceAppStore"
    static let sourceNintendo = "sourceNintendo"
    static let sourceXbox = "sourceXbox"
    static let effectCoverColors = "effectCoverColors"
    static let statusBar = "statusBar"
    static let continueRow = "continueRow"
    static let trailerIgnoresSilent = "trailerIgnoresSilent"
    static let uiVolume = "uiVolume"
    static let sourcePlayStation = "sourcePlayStation"
    static let sourceArchive = "sourceArchive"
    static let sourceYouTube = "sourceYouTube"
    /// Play the selected game's theme song (when no trailer plays).
    static let themeSongs = "themeSongs"
    static let themeVolume = "themeVolume"
    /// Look for theme songs on Apple Music and Deezer (30-second previews).
    static let themeSearch = "themeSearch"
    /// How the Showcase grid is sorted.
    static let showcaseSort = "showcaseSort"

    static let backupKeys = [
        layoutMode, backgroundStyle, showControllerHints, directLaunch, autoPreviews, ambientEffects,
        ambientSounds, animationIntensity, autoMedia, gameOfTheDay, tapOpensDetails, bootAnimation, previewSound,
        videoPosition, platformBadges, navigationSounds, startupSound, detailLayout, navSoundStyle, launchSoundStyle, startupSoundStyle,
        ambientToneStyle, effectStyle, previewVolume, sourceWikipedia, sourceSteam, sourceRetro, sourceAppStore, sourceNintendo, sourceXbox, effectCoverColors, statusBar, continueRow, trailerIgnoresSilent, uiVolume,
        sourcePlayStation, sourceArchive, sourceYouTube, themeSongs, themeVolume, themeSearch, showcaseSort,
    ]

    /// Low Power Mode pauses video previews and lowers animation.
    static var isLowPower: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }
}

private struct UIScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    /// How big the interface is drawn: 1 on a standard iPad, larger on an external display,
    /// smaller in a small Stage Manager window.
    var uiScale: CGFloat {
        get { self[UIScaleKey.self] }
        set { self[UIScaleKey.self] = newValue }
    }
}

private struct ArtworkTintKey: EnvironmentKey {
    static let defaultValue: Color = Theme.accent
}

extension EnvironmentValues {
    /// Deep colour from the selected game's artwork, for filled controls.
    var artworkTint: Color {
        get { self[ArtworkTintKey.self] }
        set { self[ArtworkTintKey.self] = newValue }
    }
}

/// How the game page (ⓘ) is laid out. Saved, so it stays after a restart.
enum DetailLayout: String, CaseIterable, Identifiable {
    case hero, theatre, tabs, panel
    var id: String { rawValue }

    var title: String {
        switch self {
        case .hero: return "Hero"
        case .theatre: return "Theatre"
        case .tabs: return "Tabs"
        case .panel: return "Panel"
        }
    }

    /// What the layout shows, for the explanation under the choice in Settings.
    var explanation: String {
        switch self {
        case .hero:
            return "Big background image with the cover, title and buttons on top. Tap Trailer to play the video in that same banner. Scroll down for stats, screenshots, the description and details."
        case .theatre:
            return "A large video frame at the top with a play button in the middle and a full-screen button. Below it: cover, title, rating, a short description and the buttons, then stats and screenshots."
        case .tabs:
            return "A shorter header with cover, title and buttons, then four tabs: Overview (description and details), Trailer (plays straight away), Screenshots (a grid) and Stats. L and R on a controller switch tabs."
        case .panel:
            return "The background image or trailer fills the whole screen like a console store page. All info sits in a frosted panel on the right; Trailer and full screen are at the bottom left."
        }
    }
}

/// Where the preview video plays in the Console carousel.
enum VideoPosition: String, CaseIterable, Identifiable {
    case background, banner
    var id: String { rawValue }

    var title: String {
        switch self {
        case .background: return "Full background"
        case .banner: return "Top banner"
        }
    }

    var subtitle: String {
        switch self {
        case .background: return "Video fills the screen behind the covers"
        case .banner: return "Video in a wide band above the covers"
        }
    }

    var icon: String {
        switch self {
        case .background: return "rectangle.inset.filled"
        case .banner: return "rectangle.tophalf.inset.filled"
        }
    }
}

enum AnimationIntensity: String, CaseIterable, Identifiable {
    case off, subtle, full
    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .subtle: return "Subtle"
        case .full: return "Full"
        }
    }

    var factor: Double {
        switch self {
        case .off: return 0
        case .subtle: return 0.5
        case .full: return 1
        }
    }

    /// Takes Reduce Motion and Low Power Mode into account.
    static func effective(_ raw: String, reduceMotion: Bool) -> Double {
        if reduceMotion { return 0 }
        let base = (AnimationIntensity(rawValue: raw) ?? .full).factor
        return AppSettings.isLowPower ? min(base, 0.5) : base
    }
}

