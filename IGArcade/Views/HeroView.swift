import SwiftUI
import SwiftData

/// Layout C: a big "continue playing" banner with horizontal shelves below.
struct HeroView: View {
    @Environment(\.uiScale) private var ui
    let allGames: [Game]
    @Binding var focused: Game?
    let isActive: Bool
    let actions: GameActions

    @EnvironmentObject private var controller: ControllerManager
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// 0 = banner, 1... = shelves.
    @State private var row = 0
    @State private var column = 0

    private struct Shelf: Identifiable {
        let id: String
        let title: String
        let games: [Game]
    }

    private var heroGame: Game? {
        HomeTab.recent.filter(allGames).first ?? allGames.first
    }

    private var shelves: [Shelf] {
        var result: [Shelf] = []
        let recent = Array(HomeTab.recent.filter(allGames).prefix(15))
        if !recent.isEmpty { result.append(Shelf(id: "recent", title: "Recently played", games: recent)) }
        let most = Array(HomeTab.mostPlayed.filter(allGames).prefix(15))
        if most.count >= 3 { result.append(Shelf(id: "most", title: "Most played", games: most)) }
        result.append(Shelf(id: "all", title: "All games", games: allGames))
        return result
    }

    private var target: Game? {
        if row == 0 { return heroGame }
        return shelves[safe: row - 1]?.games[safe: column]
    }

    var body: some View {
        let shelfList = shelves

        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let hero = heroGame {
                        banner(hero).id("banner")
                    }

                    ForEach(Array(shelfList.enumerated()), id: \.element.id) { shelfIndex, shelf in
                        shelfView(shelf, rowNumber: shelfIndex + 1)
                            .id(shelf.id)
                    }
                }
                .padding(.vertical, 12)
            }
            // New list (tab, folder, platform, search): start a fresh scroll view at the selected game.
            .id(allGames.map(\.uuid))
            .onChange(of: row) { _, newValue in
                withAnimation(.snappy) {
                    if newValue == 0 {
                        proxy.scrollTo("banner", anchor: .top)
                    } else if let shelf = shelves[safe: newValue - 1] {
                        proxy.scrollTo(shelf.id, anchor: .center)
                    }
                }
            }
        }
        .onAppear { focused = target }
        .onChange(of: row) { focused = target }
        .onChange(of: column) { focused = target }
        .onChange(of: allGames.map(\.persistentModelID)) { clamp(); focused = target }
        .onReceive(controller.events) { handle($0) }
    }

    // MARK: - Banner

    private func banner(_ game: Game) -> some View {
        let selected = controller.isConnected && row == 0
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let isResume = game.lastPlayed != nil

        return ZStack(alignment: .bottomLeading) {
            Rectangle()
                .fill(Theme.placeholder(for: game.name))
                .overlay {
                    if let image = game.coverImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .blur(radius: 18)
                            .opacity(0.8)
                    }
                }
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)

            HStack(alignment: .bottom, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(isResume ? "Continue playing" : "Featured")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tint)
                    Text(game.name)
                        .font(.system(size: (34) * ui, weight: .bold, design: .rounded))
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    Text(game.playSummary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    ViewThatFits(in: .horizontal) {
                        bannerButtons(game, isResume: isResume, iconOnly: false)
                        bannerButtons(game, isResume: isResume, iconOnly: true)
                    }
                    .padding(.top, 6)
                }
                Spacer(minLength: 0)
                if sizeClass != .compact {
                    CoverTile(game: game, isSelected: false)
                        .frame(width: 150 * ui, height: 200 * ui)
                }
            }
            .padding(24)
        }
        .frame(height: (sizeClass == .compact ? 240 : 290) * ui)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                selected ? AnyShapeStyle(TintShapeStyle.tint) : AnyShapeStyle(Color.white.opacity(0.12)),
                lineWidth: selected ? 4 : 1
            )
        }
        .contentShape(shape)
        .gameContextMenu(game, actions)
        .padding(.horizontal, 24)
    }

    private func bannerButtons(_ game: Game, isResume: Bool, iconOnly: Bool) -> some View {
        HStack(spacing: 10) {
            Button {
                actions.launch(game)
            } label: {
                Label(isResume ? "Resume" : "Play", systemImage: "play.fill")
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(GamePalette.buttonColor(for: game))
            TrailerButton(game: game, action: actions.trailer, iconOnly: iconOnly)
            GlassIconButton(symbol: "info", label: "Details") { actions.details(game) }
        }
    }

    // MARK: - Shelves

    private func shelfView(_ shelf: Shelf, rowNumber: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(shelf.title)
                .font(.title3.bold())
                .padding(.horizontal, 24)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(Array(shelf.games.enumerated()), id: \.element.persistentModelID) { index, game in
                            let selected = controller.isConnected && row == rowNumber && column == index
                            VStack(alignment: .leading, spacing: 6) {
                                CoverTile(game: game, isSelected: selected, cornerRadius: 16)
                                    .frame(width: 120 * ui, height: 160 * ui)
                                    .scaleEffect(selected ? 1.05 : 1.0)
                                Text(game.name)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .frame(width: 120 * ui, alignment: .leading)
                            }
                            .id(index)
                            .onTapGesture { actions.open(game) }
                            .gameContextMenu(game, actions)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 8)
                    .animation(.snappy, value: column)
                }
                .scrollClipDisabled()
                .onChange(of: column) { _, newValue in
                    guard row == rowNumber else { return }
                    withAnimation(.snappy) { proxy.scrollTo(newValue, anchor: .center) }
                }
            }
        }
    }

    // MARK: - Controller

    private func handle(_ input: ControllerInput) {
        guard isActive, !allGames.isEmpty else { return }
        let shelfList = shelves
        switch input {
        case .up:
            row = max(0, row - 1)
            clamp()
        case .down:
            row = min(shelfList.count, row + 1)
            clamp()
        case .left:
            if row > 0 { column = max(0, column - 1) }
        case .right:
            if row > 0, let shelf = shelfList[safe: row - 1] {
                column = min(shelf.games.count - 1, column + 1)
            }
        case .a:
            if let game = target { actions.launch(game) }
        case .y:
            if let game = target { actions.details(game) }
        default:
            break
        }
    }

    private func clamp() {
        let shelfList = shelves
        row = min(row, shelfList.count)
        if row > 0, let shelf = shelfList[safe: row - 1] {
            column = min(column, max(shelf.games.count - 1, 0))
        } else {
            column = 0
        }
    }
}
