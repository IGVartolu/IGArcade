import SwiftUI
import SwiftData

enum Theme {
    static let accent = Color(red: 0.49, green: 0.42, blue: 1.0)
    static let accentAlt = Color(red: 0.0, green: 0.82, blue: 1.0)
    static let accentGradient = LinearGradient(colors: [accentAlt, accent], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let backgroundBottom = Color(red: 0.01, green: 0.01, blue: 0.04)

    private static let placeholderPalettes: [[Color]] = [
        [Color(red: 0.36, green: 0.20, blue: 0.95), Color(red: 0.10, green: 0.05, blue: 0.35)],
        [Color(red: 0.00, green: 0.65, blue: 0.90), Color(red: 0.02, green: 0.15, blue: 0.35)],
        [Color(red: 0.95, green: 0.20, blue: 0.55), Color(red: 0.30, green: 0.03, blue: 0.25)],
        [Color(red: 0.10, green: 0.80, blue: 0.55), Color(red: 0.02, green: 0.22, blue: 0.20)],
        [Color(red: 1.00, green: 0.55, blue: 0.15), Color(red: 0.35, green: 0.08, blue: 0.05)],
    ]

    /// Stable colour per game name for games without a cover.
    static func placeholder(for name: String) -> LinearGradient {
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        let colors = placeholderPalettes[sum % placeholderPalettes.count]
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

enum LayoutMode: String, CaseIterable, Identifiable {
    case carousel, library, hero, split, showcase
    var id: String { rawValue }

    var title: String {
        switch self {
        case .carousel: return "Carousel"
        case .library: return "Grid"
        case .hero: return "Hero"
        case .split: return "List"
        case .showcase: return "Showcase"
        }
    }

    var subtitle: String {
        switch self {
        case .carousel: return "Big centred cover with a blurred backdrop"
        case .library: return "Sidebar, search and a dense cover grid"
        case .hero: return "Continue-playing banner with shelves"
        case .split: return "Game list with a large detail panel"
        case .showcase: return "Cover grid with a details panel; the trailer plays in the panel"
        }
    }

    var icon: String {
        switch self {
        case .carousel: return "rectangle.stack.fill"
        case .library: return "square.grid.3x3.fill"
        case .hero: return "play.rectangle.fill"
        case .split: return "list.bullet.rectangle.fill"
        case .showcase: return "rectangle.split.2x1.fill"
        }
    }
}

enum HomeTab: String, CaseIterable, Identifiable {
    case all, favorites, recent, mostPlayed
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All Games"
        case .favorites: return "Favourites"
        case .recent: return "Recent"
        case .mostPlayed: return "Most Played"
        }
    }

    var icon: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .favorites: return "heart"
        case .recent: return "clock"
        case .mostPlayed: return "flame"
        }
    }

    func filter(_ games: [Game]) -> [Game] {
        switch self {
        case .all:
            return games
        case .favorites:
            return games.filter(\.isFavorite)
        case .recent:
            return games
                .filter { $0.lastPlayed != nil }
                .sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
        case .mostPlayed:
            return games
                .filter { $0.playCount > 0 }
                .sorted { $0.playCount > $1.playCount }
        }
    }
}

/// What a layout can ask the home screen to do with a game.
struct GameActions {
    /// Starts the game.
    let launch: (Game) -> Void
    /// Tap on a game: opens the detail screen or launches, depending on Settings.
    let open: (Game) -> Void
    let details: (Game) -> Void
    let edit: (Game) -> Void
    let delete: (Game) -> Void
    let toggleFavorite: (Game) -> Void
    /// Plays the game's trailer full screen.
    let trailer: (Game) -> Void
    /// Moves a dragged game (by ID) onto another game's position in All Games.
    let move: (String, Game) -> Void
    /// Your folders, for the "Folders" menu on each game.
    let folders: [GameFolder]
    let toggleFolder: (Game, GameFolder) -> Void
    /// Opens the folder editor for a new folder, with this game already in it.
    let newFolder: (Game?) -> Void
}

extension View {
    /// Hold a cover until it lifts, then drop it on another cover to swap places in All Games.
    @ViewBuilder
    func reorderable(_ game: Game, enabled: Bool, actions: GameActions) -> some View {
        if enabled {
            self
                .draggable(game.uuid.uuidString) {
                    CoverTile(game: game, isSelected: true, cornerRadius: 14)
                        .frame(width: 96, height: 128)
                }
                .dropDestination(for: String.self) { items, _ in
                    guard let id = items.first, id != game.uuid.uuidString else { return false }
                    actions.move(id, game)
                    return true
                }
        } else {
            self
        }
    }
}

/// "Trailer" button shown next to Play when a game has a video.
struct TrailerButton: View {
    let game: Game
    let action: (Game) -> Void
    /// Show a greyed-out button when there's no trailer, so the row keeps its width.
    var keepsSpace: Bool = false
    /// Just the icon, for rows where the word doesn't fit.
    var iconOnly: Bool = false

    var body: some View {
        let hasTrailer = game.hasTrailer
        if iconOnly, hasTrailer || keepsSpace {
            GlassIconButton(symbol: "play.rectangle.fill", label: "Trailer", white: true) { action(game) }
                .disabled(!hasTrailer)
                .opacity(hasTrailer ? 1 : 0.35)
                .accessibilityHint(hasTrailer ? "" : "No trailer for this game")
        } else if hasTrailer || keepsSpace {
            Button {
                action(game)
            } label: {
                Label("Trailer", systemImage: "play.rectangle.fill")
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            .buttonStyle(FrostedButtonStyle())
            .disabled(!hasTrailer)
            .opacity(hasTrailer ? 1 : 0.35)
            .accessibilityHint(hasTrailer ? "" : "No trailer for this game")
        }
    }
}

extension View {
    func gameContextMenu(_ game: Game, _ actions: GameActions) -> some View {
        contextMenu {
            Button("Play", systemImage: "play.fill") { actions.launch(game) }
            Button("Details", systemImage: "info.circle") { actions.details(game) }
            Button(game.isFavorite ? "Remove from Favourites" : "Add to Favourites",
                   systemImage: game.isFavorite ? "heart.slash" : "heart") { actions.toggleFavorite(game) }
            Menu {
                ForEach(actions.folders) { folder in
                    Button {
                        actions.toggleFolder(game, folder)
                    } label: {
                        if game.folderIDs.contains(folder.id) {
                            Label(folder.name, systemImage: "checkmark")
                        } else {
                            Label(folder.name, systemImage: folder.icon)
                        }
                    }
                }
                Divider()
                Button("New folder…", systemImage: "folder.badge.plus") { actions.newFolder(game) }
            } label: {
                Label("Folders", systemImage: "folder")
            }
            Button("Edit", systemImage: "pencil") { actions.edit(game) }
            Button("Delete", systemImage: "trash", role: .destructive) { actions.delete(game) }
        }
    }
}

/// Small round glass button used next to Play.
/// White X on frosted glass: readable on any artwork.
struct CloseButton: View {
    @Environment(\.uiScale) private var ui
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 17 * ui, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 44 * ui, height: 44 * ui)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.25)))
                .environment(\.colorScheme, .dark)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }
}

struct GlassIconButton: View {
    @Environment(\.uiScale) private var ui
    let symbol: String
    let label: String
    /// Whole button size (glass included); nil keeps the standard 44 pt.
    var size: CGFloat? = nil
    var iconSize: CGFloat? = nil
    /// White icon instead of the accent colour.
    var white: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            let side = size.map { $0 - 14 } ?? 30 * ui
            let icon = Image(systemName: symbol)
                .font(.system(size: iconSize ?? 17 * ui, weight: .semibold))
                .frame(width: side, height: side)
            if white {
                icon.foregroundStyle(.white)
            } else {
                icon
            }
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(label)
        .help(label)
    }
}

struct CoverTile: View {
    @Environment(\.uiScale) private var ui
    let game: Game
    let isSelected: Bool
    var cornerRadius: CGFloat = 22
    /// Platform badge as just the icon, for small covers.
    var badgeIconOnly: Bool = false

    @AppStorage(AppSettings.platformBadges) private var showPlatformBadge = true
    @Environment(\.artworkTint) private var artworkTint

    var body: some View {
        tile
            .overlay(alignment: .topLeading) {
                if showPlatformBadge {
                    PlatformBadge(platform: game.platform, iconOnly: badgeIconOnly)
                        .padding(badgeIconOnly ? 6 : 8)
                }
            }
            .overlay(alignment: .topTrailing) {
                if game.isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.pink)
                        .padding(6)
                        .background(.black.opacity(0.45), in: Circle())
                        .padding(8)
                        .accessibilityLabel("Favourite")
                }
            }
    }

    @ViewBuilder
    private var tile: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Rectangle()
            .fill(Theme.placeholder(for: game.name))
            .overlay {
                if let image = game.coverImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: 34 * ui))
                        Text(game.name)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(.white)
                    .padding(12)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    isSelected ? AnyShapeStyle(TintShapeStyle.tint) : AnyShapeStyle(Color.white.opacity(0.16)),
                    lineWidth: isSelected ? 4 : 1
                )
            }
            .shadow(color: isSelected ? artworkTint.opacity(0.8) : .black.opacity(0.5),
                    radius: isSelected ? 22 : 12,
                    y: isSelected ? 0 : 6)
            .contentShape(shape)
    }
}

struct ControllerHintBar: View {
    var body: some View {
        HStack(spacing: 18) {
            hint("a.circle.fill", "Play")
            hint("y.circle.fill", "Details")
            hint("x.circle.fill", "Add")
            hint("l1.rectangle.roundedbottom.fill", "Tabs")
        }
        .font(.footnote.weight(.semibold))
        .lineLimit(1)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
    }

    private func hint(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.body)
            Text(title)
        }
    }
}

struct EmptyStateView: View {
    @Environment(\.uiScale) private var ui
    let tab: HomeTab
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: tab == .all ? "gamecontroller" : (tab == .favorites ? "heart" : "clock.arrow.circlepath"))
                .font(.system(size: (64) * ui, weight: .light))
                .foregroundStyle(Theme.accentGradient)
            Text(tab == .all ? "No games yet" : (tab == .favorites ? "No favourites yet" : "Nothing played yet"))
                .font(.title2.bold())
            Text(tab == .all
                 ? "Add a game: search the App Store for it, or link a URL scheme or Shortcut."
                 : (tab == .favorites ? "Tap the heart on a game's detail screen to add it here." : "Games you launch will show up here."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            if tab == .all {
                Button(action: onAdd) {
                    Label("Add your first game", systemImage: "plus")
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
            }
        }
        .padding(32)
        .glassEffect(.regular, in: .rect(cornerRadius: 32))
        .padding()
    }
}

/// Step-by-step help for creating the Shortcut that opens a game.
struct ShortcutHowTo: View {
    private let steps = [
        "Open the Shortcuts app and tap +.",
        "Add the \"Open App\" action and choose your game.",
        "Rename the shortcut, for example \"Minecraft\".",
        "In IG Arcade, enter that exact shortcut name.",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(index + 1).").bold().foregroundStyle(Theme.accentAlt)
                    Text(step)
                }
            }
        }
        .font(.footnote)
    }
}
