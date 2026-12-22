import Foundation

/// Checks GitHub Releases for a newer IG Arcade. Works when the repository is public.
enum UpdateChecker {
    static let repository = "IGVartolu/IGArcade"

    enum Outcome: Equatable {
        case upToDate(String)
        case available(version: String, url: URL, notes: String)
        case failed(String)
    }

    static func check(current: String) async -> Outcome {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            return .failed("Couldn't check for updates.")
        }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("IGArcade", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else {
            return .failed("No connection. Try again later.")
        }
        if status == 404 {
            return .failed("No published releases found. Update checks work once the GitHub repository is public and has a release.")
        }
        guard status == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else {
            return .failed("GitHub didn't answer. Try again later.")
        }
        let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let page = (json["html_url"] as? String).flatMap(URL.init(string:))
            ?? URL(string: "https://github.com/\(repository)/releases")!
        if isNewer(latest, than: current) {
            return .available(version: latest, url: page, notes: json["body"] as? String ?? "")
        }
        return .upToDate(latest)
    }

    /// "1.22.0" > "1.21.3"
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0
            let r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}

/// What changed in each version, newest first (shown in About → What's new).
enum Changelog {
    static let entries: [(version: String, notes: [String])] = [
        ("1.33.7", ["iPhone: the top bar sits right under the Dynamic Island instead of leaving an empty strip above it"]),
        ("1.33.6", ["Settings no longer opens and closes by itself over and over (and then crashes) on some iPads"]),
        ("1.33.5", ["Game page: buttons keep their shape on narrow screens, and the page no longer runs off the edge",
                    "List, and Hero and rows: the Trailer button shrinks to an icon when there's no room"]),
        ("1.33.4", ["Console carousel: no more lighter bar at the bottom of the screen, on iPhone and iPad",
                    "The glow around the selected cover is no longer cut off"]),
        ("1.33.3", ["Choosing a file from Files (MP3, IPA, images, video, backup) now works in sideloaded copies of IG Arcade",
                    "Music: messages appear right below the button, and you can switch theme songs on there"]),
        ("1.33.2", ["Add Game: files picked in Files (IPA, cover, background, video, screenshots, theme) are used again",
                    "Read from IPA: uses the app ID the game is installed under when your sideloading app changed it"]),
        ("1.33.1", ["Showcase: leaving full screen goes back to the small player and keeps playing"]),
        ("1.33", ["Landscape: tabs back on the logo row with a fixed width",
                  "Showcase: four columns again, the panel lines up with My Library",
                  "Soft rain in cover colours; tap the orange badge in Add Game to see what's needed"]),
        ("1.32", ["Showcase: the Trailer button plays the trailer in the panel, with a full-screen button",
                  "Top bar: bigger tabs centred on screen, smaller clock with the time first, bigger white buttons",
                  "Covers: clearer edges, small platform icons and five columns in Showcase landscape"]),
        ("1.31", ["Showcase: selection in the accent colour, three equal buttons, play stats under the title, sort menu",
                  "Showcase: the panel keeps its size with wide pictures; tap the description for the game page",
                  "Theme songs: start and end stay inside 30-second Apple Music and Deezer previews"]),
        ("1.30", ["Theme songs: choose the start, end and volume per game in Edit → Music",
                  "New background effect: soft rain",
                  "Clock and battery sit centred in the top bar"]),
        ("1.29", [
            "New Showcase layout: cover grid with a details panel, the trailer plays in the panel",
            "Theme songs: Apple Music and Deezer previews, your own MP3 or a link, never together with a trailer",
            "More trailers: Steam by exact store ID, PlayStation Store, Internet Archive and YouTube",
            "Find trailers online and paste a YouTube link in Edit → Trailer",
        ]),
        ("1.28.1", ["Fix: deleting a file from What's using space could close the app"]),
        ("1.28", [
            "Delete files from What's using space: swipe a file or folder, or delete everything IG Arcade didn't make at once",
        ]),
        ("1.27", [
            "Storage: What's using space shows the biggest folders and files, also hidden ones",
            "Game library size is measured at the real database",
        ]),
        ("1.26", [
            "Much smaller image cache: screen-size copies, capped at 500 MB",
            "Gallery images are no longer saved; the big cache from older versions is removed once",
            "Storage shows IG Arcade's total size and what takes the space",
        ]),
        ("1.25", [
            "Add Game: one Save button (long press for Save & add another)",
            "Artwork page: cover and background side by side, tap a tile to change it",
            "Screenshots can be added from Files too; the preview card updates as you type",
        ]),
        ("1.24", [
            "Add Game: name first, one-line help, details fold away until you pick a match",
            "Picking a match finds sharp artwork straight away and sets the platform",
            "Paste an App Store link to fill in the app ID; Save & add another; confirm before discarding changes",
            "Home: darker scrim behind the title, clearer play time, + menu for new game or folder",
        ]),
        ("1.23", [
            "Xbox Store as a new source: 4K posters, 4K backgrounds, screenshots and trailers",
            "Automatic artwork only uses sharp images; the gallery shows 4K, 2K and HD badges",
            "Change artwork straight from the game page",
        ]),
        ("1.22", [
            "Play time is measured from launch and shown once there is data",
            "Relative dates everywhere, cleaner game page cards, Read more for long descriptions",
            "Stats moved to its own screen (chart button on the home screen)",
            "Settings reorganised into groups, with Game info and Storage & backup pages",
            "Manage folders: rename, reorder and delete",
            "About: check for updates, what's new, credits and build info",
            "Add Game: clear instructions and fewer options",
        ]),
        ("1.21", ["Continue playing row is back as a setting", "Effects pause during trailers and in Low Power Mode", "Even stat cards and 16:9 screenshots"]),
        ("1.20", ["Play time and stats", "Duplicate finder", "Folder themes", "Clock with iPad and controller battery", "Fix missing artwork"]),
        ("1.19", ["Artwork gallery from Steam, Nintendo, Wikipedia, Libretro and the App Store", "Pick images from Google, Bing, DuckDuckGo and nintendo.com"]),
        ("1.18", ["Add Game starts with the name, matching games fill in the details live", "Tap artwork to change it"]),
        ("1.17", ["Ambient effects can use the selected cover's colours"]),
        ("1.16", ["Nintendo eShop source for Switch and Switch 2"]),
        ("1.15", ["Sound and effect styles, trailer volume, choose your info sources"]),
        ("1.14", ["Four game page layouts: Hero, Theatre, Tabs and Panel"]),
        ("1.13", ["Better game info lookup through Wikipedia search"]),
        ("1.12", ["New Add/Edit Game with sidebar pages"]),
        ("1.11", ["New Settings with sidebar pages, startup sound"]),
        ("1.10", ["Works on an external display and in Stage Manager"]),
        ("1.9", ["Calmer colours, artwork tint everywhere, portrait layout fixes"]),
        ("1.8", ["Search, artwork-coloured Play, frosted Trailer, navigation sounds"]),
        ("1.7", ["Game info from Wikipedia: release date, genre, developer, publisher, description"]),
        ("1.6", ["Folders, platform filter bar and badges, your own platform logos"]),
        ("1.5", ["Drag games into your own order"]),
        ("1.4", ["Background image on select, Trailer button"]),
        ("1.3", ["Instant trailers, full-screen video, manual details and screenshots"]),
        ("1.2", ["Trailers, game page, ambient effects and sounds, startup animation"]),
        ("1.1", ["Background styles, open games directly by app ID, backup"]),
        ("1.0", ["First version: carousel and grid, covers, recents, controller support"]),
    ]
}
