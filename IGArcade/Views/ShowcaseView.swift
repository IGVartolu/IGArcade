import SwiftUI
import SwiftData

/// How the Showcase grid is sorted.
enum ShowcaseSort: String, CaseIterable, Identifiable {
    case standard, name, recentlyPlayed, mostPlayed, releaseYear, recentlyAdded
    var id: String { rawValue }
    var title: String {
        switch self {
        case .standard: return "Your order"
        case .name: return "A–Z"
        case .recentlyPlayed: return "Recently played"
        case .mostPlayed: return "Most played"
        case .releaseYear: return "Release year"
        case .recentlyAdded: return "Recently added"
        }
    }
    var icon: String {
        switch self {
        case .standard: return "hand.draw"
        case .name: return "textformat"
        case .recentlyPlayed: return "clock"
        case .mostPlayed: return "flame"
        case .releaseYear: return "calendar"
        case .recentlyAdded: return "plus.circle"
        }
    }

    func apply(_ games: [Game]) -> [Game] {
        switch self {
        case .standard:
            return games
        case .name:
            return games.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .recentlyPlayed:
            return games.sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
        case .mostPlayed:
            return games.sorted {
                $0.playSeconds != $1.playSeconds ? $0.playSeconds > $1.playSeconds : $0.playCount > $1.playCount
            }
        case .releaseYear:
            return games.sorted { ($0.releaseDate ?? .distantPast) > ($1.releaseDate ?? .distantPast) }
        case .recentlyAdded:
            return games.sorted { $0.createdAt > $1.createdAt }
        }
    }
}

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
    /// false while the game page or a full-screen trailer is open.
    var playerAllowed: Bool = true

    @EnvironmentObject private var controller: ControllerManager
    @AppStorage(AppSettings.previewSound) private var previewSound = false
    @AppStorage(AppSettings.showcaseSort) private var sortRaw = ShowcaseSort.standard.rawValue
    @State private var selectedIndex = 0
    @State private var columns = 4
    /// Trailer started with the Trailer button, or turned off with it (back to the picture).
    @State private var inlineOn: PersistentIdentifier?
    @State private var inlineOff: PersistentIdentifier?

    private var sort: ShowcaseSort { ShowcaseSort(rawValue: sortRaw) ?? .standard }
    /// The games in the chosen order.
    private var shown: [Game] { sort.apply(games) }

    var body: some View {
        let list = shown
        GeometryReader { geo in
            let wide = geo.size.width > 760
            let panelWidth = wide ? min(max(geo.size.width * 0.42, 380), 560 * ui) : geo.size.width - 32
            let gridWidth = wide ? geo.size.width - panelWidth - 52 : geo.size.width - 32
            let tile = 128 * ui
            let count = max(2, Int((gridWidth + 14) / (tile + 14)))
            Group {
                if wide {
                    HStack(alignment: .top, spacing: 20) {
                        grid(list, count: count)
                        if let game = list[safe: selectedIndex] {
                            panel(game, width: panelWidth)
                                // Same top as the MY LIBRARY header (the grid's padding).
                                .padding(.top, 14)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                } else {
                    VStack(spacing: 12) {
                        if let game = list[safe: selectedIndex] {
                            compactPanel(game)
                        }
                        grid(list, count: count)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }
            .task(id: count) { columns = count }
        }
        .onAppear { reselect() }
        .onChange(of: selectedIndex) {
            focused = shown[safe: selectedIndex]
            resetInlineTrailer()
        }
        .onDisappear { resetInlineTrailer() }
        .onChange(of: list.map(\.persistentModelID)) { reselect() }
        .onReceive(controller.events) { handle($0) }
    }

    // MARK: - Grid

    private func grid(_ list: [Game], count: Int) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    libraryHeader(count: list.count)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: count), spacing: 18) {
                        ForEach(Array(list.enumerated()), id: \.element.persistentModelID) { index, game in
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
                                .reorderable(game, enabled: canReorder && sort == .standard, actions: actions)
                        }
                    }
                }
                // Room for the selected cover's glow and bigger size.
                .padding(14)
            }
            .scrollIndicators(.hidden)
            .id(list.map(\.uuid))
            .onAppear { proxy.scrollTo(selectedIndex, anchor: .center) }
            .onChange(of: selectedIndex) { _, newValue in
                withAnimation(.snappy) { proxy.scrollTo(newValue, anchor: .center) }
            }
        }
    }

    private func libraryHeader(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("MY LIBRARY")
                .font(.caption.weight(.bold))
                .tracking(1.2)
            Text("· \(count.counted("game"))")
                .font(.caption)
            Spacer(minLength: 8)
            Menu {
                Picker("Sort", selection: $sortRaw) {
                    ForEach(ShowcaseSort.allCases) { option in
                        Label(option.title, systemImage: option.icon).tag(option.rawValue)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.arrow.down")
                    Text(sort.title)
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .glassEffect(.regular, in: .capsule)
            }
            .accessibilityLabel("Sort, \(sort.title)")
        }
        .foregroundStyle(.white.opacity(0.85))
        .shadow(color: .black.opacity(0.6), radius: 4)
        .padding(.leading, 4)
    }

    /// Same selection as the Carousel: accent border, a soft glow in the artwork's colour and a little bigger.
    private func tile(_ game: Game, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverTile(game: game, isSelected: selected, cornerRadius: 16, badgeIconOnly: true)
                .aspectRatio(3 / 4, contentMode: .fit)
                .scaleEffect(selected ? 1.05 : 1)
                .zIndex(selected ? 1 : 0)
            Text(game.name)
                .font(.caption.weight(selected ? .bold : .semibold))
                .foregroundStyle(.white.opacity(selected ? 1 : 0.85))
                .shadow(color: .black.opacity(0.7), radius: 4)
                .lineLimit(1)
                .padding(.top, selected ? 4 : 0)
        }
        .contentShape(Rectangle())
        .zIndex(selected ? 1 : 0)
        .animation(.snappy, value: selected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Panel

    private func panel(_ game: Game, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            media(game)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(12)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header(game)
                    buttons(game)
                    description(game)
                    infoCard(game)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
            .scrollIndicators(.hidden)
        }
        // The panel's size never depends on the picture or trailer inside it.
        .frame(width: width)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .id(game.persistentModelID)
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: game.persistentModelID)
    }

    /// Trailer when it plays, else the background image (or the cover, blurred). Always 16:9.
    private func media(_ game: Game) -> some View {
        Color.black
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let backdrop = game.backdropImage {
                    Image(uiImage: backdrop).resizable().scaledToFill()
                } else if let cover = game.coverImage {
                    Image(uiImage: cover).resizable().scaledToFill().blur(radius: 24).opacity(0.8)
                } else {
                    Rectangle().fill(Theme.placeholder(for: game.name))
                }
            }
            .overlay {
                if trailerPlaying(game) {
                    let started = inlineOn == game.persistentModelID
                    if game.videoURL != nil {
                        VideoPreviewLayer(game: game, delay: started ? 0 : 0.6, token: previewToken, showsGradient: false)
                    } else if let youTube = game.youTubeID {
                        YouTubePlayerView(videoID: youTube, muted: !(previewSound || started))
                    }
                }
            }
            .clipped()
            .overlay(alignment: .topTrailing) {
                if trailerPlaying(game) {
                    GlassIconButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Full screen", white: true) {
                        actions.trailer(game)
                    }
                    .padding(10)
                }
            }
    }

    private func header(_ game: Game) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(game.name)
                .font(.system(size: 26 * ui, weight: .bold, design: .rounded))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            chips(game)
            Label(statsLine(game), systemImage: "clock")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Last played yesterday · 2 h 10 min played".
    private func statsLine(_ game: Game) -> String {
        guard let last = game.lastPlayed else { return "Not played yet" }
        return "Last played \(last.relativeText) · \(game.playTimeText) played"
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

    /// Play on its own row, then three equal buttons.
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
                let playing = trailerPlaying(game)
                secondaryButton(playing ? "Picture" : "Trailer", symbol: playing ? "photo" : "play.rectangle.fill",
                                enabled: game.hasTrailer) {
                    toggleInlineTrailer(game)
                }
                .accessibilityHint(game.hasTrailer ? "" : "No trailer for this game")
                secondaryButton("Favourite", symbol: game.isFavorite ? "heart.fill" : "heart",
                                tint: game.isFavorite ? .pink : nil) {
                    actions.toggleFavorite(game)
                }
                .accessibilityLabel(game.isFavorite ? "Remove from Favourites" : "Add to Favourites")
                secondaryButton("Details", symbol: "info.circle") { actions.details(game) }
            }
        }
    }

    private func secondaryButton(_ title: String, symbol: String, enabled: Bool = true, tint: Color? = nil,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.headline)
                    .foregroundStyle(tint ?? .white)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(FrostedPanelButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    /// Tapping the description opens the game page with everything.
    @ViewBuilder
    private func description(_ game: Game) -> some View {
        if !game.appDescription.trimmed.isEmpty {
            Button {
                actions.details(game)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(game.appDescription)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(5)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 4) {
                        Text("More")
                        Image(systemName: "chevron.right")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the game page")
        }
    }

    @ViewBuilder
    private func infoCard(_ game: Game) -> some View {
        let rows = [("Developer", game.developer), ("Publisher", game.publisher),
                    ("Released", game.releaseDate.map { $0.formatted(date: .long, time: .omitted) } ?? ""),
                    ("Started", game.playCount == 0 ? "" : game.playCount.counted("time"))]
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
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text(statsLine(game))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button {
                    actions.launch(game)
                } label: {
                    Label("Play", systemImage: "play.fill").font(.headline)
                }
                .buttonStyle(.glassProminent)
                .tint(GamePalette.buttonColor(for: game))
                if game.hasTrailer {
                    GlassIconButton(symbol: trailerPlaying(game) ? "photo" : "play.rectangle",
                                    label: trailerPlaying(game) ? "Show picture" : "Play trailer") {
                        toggleInlineTrailer(game)
                    }
                }
                GlassIconButton(symbol: "info", label: "Details") { actions.details(game) }
            }
        }
        .padding(10)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    // MARK: - Trailer in the panel

    /// The trailer plays in the panel: started with the Trailer button, or automatically
    /// (Play trailers automatically), unless the Trailer button turned it off for this game.
    private func trailerPlaying(_ game: Game) -> Bool {
        guard playerAllowed, game.hasTrailer else { return false }
        let id = game.persistentModelID
        if inlineOff == id { return false }
        return inlineOn == id || previews
    }

    /// Trailer button: play the trailer in the small picture, or go back to the picture.
    private func toggleInlineTrailer(_ game: Game) {
        let id = game.persistentModelID
        if trailerPlaying(game) {
            inlineOn = nil
            inlineOff = id
            PreviewPlayer.shared.stop()
            PreviewPlayer.shared.setSound(previewSound)
            // Picture again: the theme song may play.
            ThemePlayer.shared.select(game, trailerWillPlay: false)
        } else {
            inlineOff = nil
            inlineOn = id
            ThemePlayer.shared.stop()
            // You asked for it, so it plays with sound.
            PreviewPlayer.shared.setSound(true)
        }
    }

    private func resetInlineTrailer() {
        if inlineOn != nil {
            PreviewPlayer.shared.stop()
            PreviewPlayer.shared.setSound(previewSound)
        }
        inlineOn = nil
        inlineOff = nil
    }

    // MARK: - Controller

    private func handle(_ input: ControllerInput) {
        let list = shown
        guard isActive, !list.isEmpty else { return }
        let last = list.count - 1
        switch input {
        case .left: selectedIndex = max(0, selectedIndex - 1)
        case .right: selectedIndex = min(last, selectedIndex + 1)
        case .up: selectedIndex = max(0, selectedIndex - columns)
        case .down: selectedIndex = min(last, selectedIndex + columns)
        case .a: if let game = list[safe: selectedIndex] { actions.launch(game) }
        case .y: if let game = list[safe: selectedIndex] { actions.details(game) }
        default: break
        }
    }

    /// Keeps the same game selected when the list or its order changes.
    private func reselect() {
        let list = shown
        if let focused, let index = list.firstIndex(where: { $0.persistentModelID == focused.persistentModelID }) {
            selectedIndex = index
        } else {
            selectedIndex = min(selectedIndex, max(list.count - 1, 0))
        }
        focused = list[safe: selectedIndex]
    }
}

/// Rounded frosted button for the Showcase panel's row of three.
private struct FrostedPanelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.25)))
            .environment(\.colorScheme, .dark)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}
