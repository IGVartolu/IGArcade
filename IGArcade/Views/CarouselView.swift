import SwiftUI
import SwiftData

/// Layout A: console-style row of covers. The selected cover is enlarged and centred.
/// In banner mode the selected game's video plays in a wide band above the covers.
struct CarouselView: View {
    @Environment(\.uiScale) private var ui
    let games: [Game]
    @Binding var focused: Game?
    let isActive: Bool
    let actions: GameActions
    var bannerMode: Bool = false
    var previews: Bool = true
    var canReorder: Bool = false

    @EnvironmentObject private var controller: ControllerManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppSettings.animationIntensity) private var intensityRaw = AnimationIntensity.full.rawValue
    @State private var selectedIndex = 0
    @AppStorage(AppSettings.continueRow) private var showContinueRow = false

    /// How far the dark fade continues below the covers; anything past the screen edge isn't visible.
    private static let fadeOverrun: CGFloat = 200

    /// Height of the Continue playing cards; leaves room for the covers on small screens.
    private func continueRowHeight(_ size: CGSize) -> CGFloat {
        max(70, min(size.height * 0.14, 120))
    }

    var body: some View {
        GeometryReader { geo in
            Group {
                if bannerMode {
                    bannerLayout(size: geo.size)
                } else {
                    backgroundLayout(size: geo.size)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onAppear { focused = games[safe: selectedIndex] }
        .onChange(of: selectedIndex) { focused = games[safe: selectedIndex] }
        .onChange(of: games.map(\.persistentModelID)) { reselect() }
        .onReceive(controller.events) { input in
            guard isActive else { return }
            switch input {
            case .left: selectedIndex = max(0, selectedIndex - 1)
            case .right: selectedIndex = min(max(games.count - 1, 0), selectedIndex + 1)
            case .a: if let game = games[safe: selectedIndex] { actions.launch(game) }
            case .y: if let game = games[safe: selectedIndex] { actions.details(game) }
            default: break
            }
        }
    }

    // MARK: - Full background (video behind everything)

    private func backgroundLayout(size: CGSize) -> some View {
        let tileHeight = showContinueRow
            ? max(110, min(size.height * 0.42, 400 * ui))
            : max(120, min(size.height * 0.55, 440 * ui))
        let fadeHeight = size.height * 0.45

        return VStack(spacing: 14) {
            Spacer(minLength: 0)
            coverRow(tileHeight: tileHeight, width: size.width)
            if let game = games[safe: selectedIndex] {
                VStack(spacing: 6) {
                    Text(game.name)
                        .font(.system(size: (30) * ui, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(game.playSummary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    playButtons(game)
                        .padding(.top, 6)
                }
                .padding(.horizontal)
            }
            Spacer(minLength: 0)
            if showContinueRow {
                ContinueRow(games: games, height: continueRowHeight(size), actions: actions)
                    .padding(.bottom, 12)
            }
        }
        .background(alignment: .bottom) {
            // Keeps the title readable over artwork that has its own lettering.
            // The solid part runs on past this view, behind the controller hints and the home indicator:
            // ignoresSafeArea doesn't stretch a view with a fixed height, which left a lighter bar there.
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black.opacity(0.7), location: fadeHeight / (fadeHeight + Self.fadeOverrun)),
                .init(color: .black.opacity(0.7), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            .frame(height: fadeHeight + Self.fadeOverrun)
            .padding(.bottom, -Self.fadeOverrun)
            .allowsHitTesting(false)
        }
    }

    // MARK: - Top banner (video in a wide band, covers below)

    private func bannerLayout(size: CGSize) -> some View {
        let horizontalPadding: CGFloat = size.width > 700 ? 28 : 16
        let bannerHeight = showContinueRow ? max(200, size.height * 0.48) : max(200, size.height * 0.58)
        let tileHeight = showContinueRow
            ? max(90, min(size.height * 0.22, 260 * ui))
            : max(100, min(size.height * 0.30, 300 * ui))

        return VStack(spacing: 12) {
            if let game = games[safe: selectedIndex] {
                banner(game, height: bannerHeight)
                    .padding(.horizontal, horizontalPadding)
                    .padding(.top, 8)
            }
            coverRow(tileHeight: tileHeight, width: size.width)
            Spacer(minLength: 0)
            if showContinueRow {
                ContinueRow(games: games, height: continueRowHeight(size), actions: actions)
                    .padding(.bottom, 12)
            }
        }
    }

    private func banner(_ game: Game, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let intensity = AnimationIntensity.effective(intensityRaw, reduceMotion: reduceMotion)

        return ZStack(alignment: .bottomLeading) {
            // Artwork under the video: background image, else colours from the cover.
            Group {
                if let image = game.backdropImage {
                    KenBurnsImage(image: image, intensity: intensity)
                } else {
                    AmbienceView(colors: GamePalette.colors(for: game), intensity: intensity)
                }
            }
            .id(game.persistentModelID)
            .transition(.opacity)

            if previews {
                VideoPreviewLayer(game: game, showsGradient: false)
            }

            LinearGradient(stops: [
                .init(color: .black.opacity(0.85), location: 0),
                .init(color: .black.opacity(0.3), location: 0.45),
                .init(color: .clear, location: 0.75),
            ], startPoint: .bottom, endPoint: .top)
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 6) {
                Text(game.name)
                    .font(.system(size: (height > 360 ? 40 : 28) * ui, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text([game.platform, game.playSummary].map(\.trimmed).filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 10) {
                    Button {
                        actions.launch(game)
                    } label: {
                        Label("Play", systemImage: "play.fill")
                            .font(.headline)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(GamePalette.buttonColor(for: game))
                    TrailerButton(game: game, action: actions.trailer)
                    GlassIconButton(symbol: "info", label: "Details") { actions.details(game) }
                }
                .padding(.top, 4)
            }
            .padding(24)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.14)) }
        .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
        .contentShape(shape)
        .onTapGesture { actions.open(game) }
        .animation(.easeInOut(duration: 0.35), value: game.persistentModelID)
    }

    // MARK: - Shared pieces

    private func coverRow(tileHeight: CGFloat, width: CGFloat) -> some View {
        let tileWidth = tileHeight * 0.75

        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: bannerMode ? 18 : 24) {
                    ForEach(Array(games.enumerated()), id: \.element.persistentModelID) { index, game in
                        CoverTile(game: game, isSelected: index == selectedIndex, cornerRadius: bannerMode ? 16 : 22)
                            .frame(width: tileWidth, height: tileHeight)
                            .scaleEffect(index == selectedIndex ? 1.0 : 0.82)
                            .opacity(index == selectedIndex ? 1.0 : 0.75)
                            .id(index)
                            .onTapGesture {
                                if index == selectedIndex {
                                    actions.open(game)
                                } else {
                                    selectedIndex = index
                                }
                            }
                            .gameContextMenu(game, actions)
                            .reorderable(game, enabled: canReorder, actions: actions)
                    }
                }
                .padding(.horizontal, max(0, (width - tileWidth) / 2))
                .frame(height: tileHeight * 1.12)
                .animation(.spring(response: 0.35, dampingFraction: 0.78), value: selectedIndex)
            }
            // Without this the selected cover's glow is cut off in a straight line above and below.
            .scrollClipDisabled()
            // New list (tab, folder, platform, search): start a fresh scroll view at the selected game.
            .id(games.map(\.uuid))
            .onAppear { proxy.scrollTo(selectedIndex, anchor: .center) }
            .onChange(of: selectedIndex) { _, newValue in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    private func playButtons(_ game: Game) -> some View {
        HStack(spacing: 10) {
            Button {
                actions.launch(game)
            } label: {
                Label("Play", systemImage: "play.fill")
                    .font(.headline)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(GamePalette.buttonColor(for: game))
            TrailerButton(game: game, action: actions.trailer, keepsSpace: true)
            GlassIconButton(symbol: "info", label: "Details") { actions.details(game) }
        }
    }

    /// Keeps the same game selected when the list changes (tab switch, launch, delete).
    private func reselect() {
        if let focused, let index = games.firstIndex(where: { $0.persistentModelID == focused.persistentModelID }) {
            selectedIndex = index
        } else {
            selectedIndex = min(selectedIndex, max(games.count - 1, 0))
        }
        focused = games[safe: selectedIndex]
    }
}
