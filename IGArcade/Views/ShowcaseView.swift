import SwiftUI
import SwiftData

/// Layout E: cover grid on the left, a details panel on the right with the trailer at the top.
/// Selecting a cover plays its trailer in the panel (when "Play trailers automatically" is on).
struct ShowcaseView: View {
    @Environment(\.uiScale) private var ui
    let games: [Game]
    @Binding var focused: Game?
    let isActive: Bool
    let actions: GameActions
    var canReorder: Bool = false
    /// Play the selected game's trailer in the panel.
    var previews: Bool = false
    var previewToken: Int = 0

    @EnvironmentObject private var controller: ControllerManager
    @Environment(\.artworkTint) private var artworkTint
    @AppStorage(AppSettings.previewSound) private var previewSound = false
    @State private var selectedIndex = 0
    @State private var columns = 4

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 760
            let panelWidth = wide ? min(max(geo.size.width * 0.42, 380), 560 * ui) : geo.size.width - 32
            let gridWidth = wide ? geo.size.width - panelWidth - 52 : geo.size.width - 32
            let tile = 128 * ui
            let count = max(2, Int((gridWidth + 14) / (tile + 14)))
            Group {
                if wide {
                    HStack(alignment: .top, spacing: 20) {
                        grid(count: count)
                        if let game = games[safe: selectedIndex] {
                            panel(game)
                                .frame(width: panelWidth)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                } else {
                    VStack(spacing: 12) {
                        if let game = games[safe: selectedIndex] {
                            compactPanel(game)
                        }
                        grid(count: count)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }
            .task(id: count) { columns = count }
        }
        .onAppear { focused = games[safe: selectedIndex] }
        .onChange(of: selectedIndex) { focused = games[safe: selectedIndex] }
        .onChange(of: games.map(\.persistentModelID)) { reselect() }
        .onReceive(controller.events) { handle($0) }
    }

    // MARK: - Grid

    private func grid(count: Int) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("MY LIBRARY")
                            .font(.caption.weight(.bold))
                            .tracking(1.2)
                            .foregroundStyle(.secondary)
                        Text(games.count.counted("game"))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.leading, 4)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: count), spacing: 16) {
                        ForEach(Array(games.enumerated()), id: \.element.persistentModelID) { index, game in
                            tile(game, selected: index == selectedIndex)
                                .id(index)
                                .onTapGesture {
                                    if index == selectedIndex {
                                        actions.open(game)
                                    } else {
                                        withAnimation(.snappy) { selectedIndex = index }
                                    }
                                }
                                .gameContextMenu(game, actions)
                                .reorderable(game, enabled: canReorder, actions: actions)
                        }
                    }
                }
                .padding(10)
            }
            .scrollIndicators(.hidden)
            .id(games.map(\.uuid))
            .onAppear { proxy.scrollTo(selectedIndex, anchor: .center) }
            .onChange(of: selectedIndex) { _, newValue in
                withAnimation(.snappy) { proxy.scrollTo(newValue, anchor: .center) }
            }
        }
    }

    private func tile(_ game: Game, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverTile(game: game, isSelected: false, cornerRadius: 16)
                .aspectRatio(3 / 4, contentMode: .fit)
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(selected ? Color.white : Color.clear, lineWidth: 3)
                }
                .shadow(color: selected ? artworkTint.opacity(0.7) : .clear, radius: 14)
                .scaleEffect(selected ? 1.04 : 1)
            Text(game.name)
                .font(.caption.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? .primary : .secondary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .animation(.snappy, value: selected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Panel

    private func panel(_ game: Game) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            media(game)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(12)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header(game)
                    buttons(game)
                    if !game.appDescription.trimmed.isEmpty {
                        Text(game.appDescription)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(5)
                    }
                    playCard(game)
                    infoCard(game)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
            .scrollIndicators(.hidden)
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .id(game.persistentModelID)
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: game.persistentModelID)
    }

    /// Trailer when it plays, else the background image (or the cover, blurred).
    @ViewBuilder
    private func media(_ game: Game) -> some View {
        ZStack {
            Color.black
            if let backdrop = game.backdropImage {
                Image(uiImage: backdrop).resizable().scaledToFill()
            } else if let cover = game.coverImage {
                Image(uiImage: cover).resizable().scaledToFill().blur(radius: 24).opacity(0.8)
            } else {
                Rectangle().fill(Theme.placeholder(for: game.name))
            }
            if previews {
                if game.videoURL != nil {
                    VideoPreviewLayer(game: game, delay: 0.6, token: previewToken, showsGradient: false)
                } else if let youTube = game.youTubeID {
                    YouTubePlayerView(videoID: youTube, muted: !previewSound)
                }
            }
        }
        .clipped()
    }

    private func header(_ game: Game) -> some View {
        HStack(alignment: .top, spacing: 14) {
            CoverTile(game: game, isSelected: true, cornerRadius: 12)
                .frame(width: 66 * ui, height: 88 * ui)
            VStack(alignment: .leading, spacing: 6) {
                Text(game.name)
                    .font(.system(size: 24 * ui, weight: .bold, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                chips(game)
            }
            Spacer(minLength: 0)
        }
    }

    private func chips(_ game: Game) -> some View {
        let values = [game.platform.trimmed,
                      game.genre.split(separator: ",").first.map { String($0).trimmed } ?? "",
                      game.releaseDate.map { $0.formatted(.dateTime.year()) } ?? ""]
            .filter { !$0.isEmpty }
        return HStack(spacing: 6) {
            ForEach(values, id: \.self) { value in
                Text(value)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.12), in: Capsule())
                    .lineLimit(1)
            }
        }
    }

    private func buttons(_ game: Game) -> some View {
        VStack(spacing: 10) {
            Button {
                actions.launch(game)
            } label: {
                Label("Play", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(GamePalette.buttonColor(for: game))
            HStack(spacing: 10) {
                TrailerButton(game: game, action: actions.trailer, keepsSpace: true)
                Spacer(minLength: 0)
                GlassIconButton(symbol: game.isFavorite ? "heart.fill" : "heart",
                                label: game.isFavorite ? "Remove from Favourites" : "Add to Favourites") {
                    actions.toggleFavorite(game)
                }
                .foregroundStyle(game.isFavorite ? Color.pink : Color.primary)
                GlassIconButton(symbol: "info", label: "Details") { actions.details(game) }
            }
        }
    }

    private func playCard(_ game: Game) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Play time")
                .font(.headline)
            row("Played", game.playSeconds >= 60 ? game.playTimeText : (game.playCount == 0 ? "Not yet" : "Less than a minute"))
            row("Last played", game.lastPlayed?.relativeText ?? "Never")
            row("Started", game.playCount == 0 ? "Never" : game.playCount.counted("time"))
        }
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder
    private func infoCard(_ game: Game) -> some View {
        let rows = [("Developer", game.developer), ("Publisher", game.publisher),
                    ("Released", game.releaseDate.map { $0.formatted(date: .long, time: .omitted) } ?? "")]
            .filter { !$0.1.trimmed.isEmpty }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(rows, id: \.0) { item in
                    row(item.0, item.1)
                }
            }
            .padding(14)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.semibold).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    /// Narrow window: trailer and buttons above the grid.
    private func compactPanel(_ game: Game) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            media(game)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            HStack(spacing: 10) {
                Text(game.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    actions.launch(game)
                } label: {
                    Label("Play", systemImage: "play.fill").font(.headline)
                }
                .buttonStyle(.glassProminent)
                .tint(GamePalette.buttonColor(for: game))
                GlassIconButton(symbol: "info", label: "Details") { actions.details(game) }
            }
        }
        .padding(10)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    // MARK: - Controller

    private func handle(_ input: ControllerInput) {
        guard isActive, !games.isEmpty else { return }
        let last = games.count - 1
        switch input {
        case .left: selectedIndex = max(0, selectedIndex - 1)
        case .right: selectedIndex = min(last, selectedIndex + 1)
        case .up: selectedIndex = max(0, selectedIndex - columns)
        case .down: selectedIndex = min(last, selectedIndex + columns)
        case .a: if let game = games[safe: selectedIndex] { actions.launch(game) }
        case .y: if let game = games[safe: selectedIndex] { actions.details(game) }
        default: break
        }
    }

    private func reselect() {
        if let focused, let index = games.firstIndex(where: { $0.persistentModelID == focused.persistentModelID }) {
            selectedIndex = index
        } else {
            selectedIndex = min(selectedIndex, max(games.count - 1, 0))
        }
        focused = games[safe: selectedIndex]
    }
}
