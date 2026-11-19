import SwiftUI

/// Bottom row on the home screen: games you played recently, or recently added ones
/// when nothing has been played yet. Wide cards with the game's background image.
struct ContinueRow: View {
    let games: [Game]
    let height: CGFloat
    let actions: GameActions

    private var played: [Game] {
        games.filter { $0.lastPlayed != nil }
            .sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
    }

    private var title: String { played.isEmpty ? "Recently added" : "Continue playing" }

    private var items: [Game] {
        let list = played.isEmpty ? games.sorted { $0.createdAt > $1.createdAt } : played
        return Array(list.prefix(10))
    }

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 28)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(items) { game in
                            card(game)
                                .onTapGesture { actions.open(game) }
                                .gameContextMenu(game, actions)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .contentMargins(.horizontal, 28, for: .scrollContent)
                .scrollClipDisabled()
            }
        }
    }

    private func card(_ game: Game) -> some View {
        let width = height * 16 / 9
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return ZStack(alignment: .bottomLeading) {
            Rectangle()
                .fill(Theme.placeholder(for: game.name))
                .overlay {
                    if let image = game.backdropImage ?? game.coverImage {
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                }
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
            HStack(spacing: 6) {
                Image(systemName: "play.fill")
                    .font(.caption2.weight(.bold))
                    .padding(6)
                    .background(GamePalette.buttonColor(for: game), in: Circle())
                Text(game.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(10)
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.14)) }
        .contentShape(shape)
    }
}


/// Frosted glass capsule: readable on any artwork (used for Trailer).
struct FrostedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.35)))
            .environment(\.colorScheme, .dark)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}
