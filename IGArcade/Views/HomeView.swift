import SwiftUI
import SwiftData

enum ActiveSheet: Identifiable {
    case add
    case edit(Game)
    case settings

    var id: String {
        switch self {
        case .add: return "add"
        case .edit(let game): return "edit-\(game.uuid.uuidString)"
        case .settings: return "settings"
        }
    }
}

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var controller: ControllerManager

    @Query(sort: Game.librarySort) private var allGames: [Game]

    @AppStorage(AppSettings.layoutMode) private var layoutRaw = LayoutMode.carousel.rawValue
    @AppStorage(AppSettings.showControllerHints) private var showHints = true
    @AppStorage(AppSettings.backgroundStyle) private var backgroundRaw = BackgroundStyle.screenshot.rawValue
    @AppStorage(AppSettings.directLaunch) private var directLaunch = true
    @AppStorage(AppSettings.autoPreviews) private var autoPreviews = false
    @AppStorage(AppSettings.ambientEffects) private var ambientEffects = true
    @AppStorage(AppSettings.animationIntensity) private var intensityRaw = AnimationIntensity.full.rawValue
    @AppStorage(AppSettings.gameOfTheDay) private var gameOfTheDayEnabled = true
    @AppStorage(AppSettings.tapOpensDetails) private var tapOpensDetails = true
    @AppStorage(AppSettings.videoPosition) private var videoPositionRaw = VideoPosition.background.rawValue

    /// Carousel with the video in a top band instead of behind everything.
    private var bannerMode: Bool {
        layout == .carousel && VideoPosition(rawValue: videoPositionRaw) == .banner
    }

    private var previewsAllowed: Bool {
        autoPreviews && !AppSettings.isLowPower
    }

    @State private var tab: HomeTab = .all
    @State private var sheet: ActiveSheet?
    @State private var detailGame: Game?
    @State private var trailerGame: Game?
    /// The game the current layout has selected; drives the background and preview.
    @State private var focusedGame: Game?
    /// Bumped when the detail screen closes so the home preview restarts.
    @State private var previewToken = 0

    private var layout: LayoutMode { LayoutMode(rawValue: layoutRaw) ?? .carousel }

    private var intensity: Double {
        AnimationIntensity.effective(intensityRaw, reduceMotion: reduceMotion)
    }

    private var gameOfTheDay: Game? {
        gameOfTheDayEnabled ? Game.gameOfTheDay(from: allGames) : nil
    }

    /// The hero layout has its own shelves, and the library has its own sidebar on wide screens.
    private var showsTabPicker: Bool {
        switch layout {
        case .carousel, .split: return true
        case .library: return sizeClass == .compact
        case .hero: return false
        }
    }

    var body: some View {
        ZStack {
            ArcadeBackground(game: layout == .library ? nil : focusedGame,
                             style: BackgroundStyle(rawValue: backgroundRaw) ?? .screenshot,
                             previews: previewsAllowed && layout != .library && !bannerMode && detailGame == nil,
                             effects: ambientEffects,
                             intensity: intensity,
                             previewToken: previewToken)

            VStack(spacing: 0) {
                topBar
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(layout)
                    .transition(.opacity)
                    .fullScreenCover(item: $trailerGame, onDismiss: { previewToken += 1 }) { game in
                        FullscreenVideoView(game: game, onPlayGame: launch)
                            .environmentObject(controller)
                    }

                if controller.isConnected && showHints {
                    ControllerHintBar()
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: controller.isConnected)
            .animation(.easeInOut(duration: 0.25), value: layout)
        }
        .environment(\.gameOfTheDayID, gameOfTheDay?.uuid)
        .sheet(item: $sheet) { item in
            switch item {
            case .add:
                GameEditorView(game: nil)
            case .edit(let game):
                GameEditorView(game: game)
            case .settings:
                SettingsView()
                    .environmentObject(controller)
            }
        }
        .fullScreenCover(item: $detailGame, onDismiss: {
            // The detail screen's trailer stops when it closes.
            PreviewPlayer.shared.stop()
            previewToken += 1
        }) { game in
            GameDetailView(game: game, actions: actions)
                .environmentObject(controller)
                .environment(\.gameOfTheDayID, gameOfTheDay?.uuid)
        }
        .onReceive(controller.events) { handle($0) }
        .onChange(of: focusedGame?.uuid) { AmbientAudio.shared.click() }
    }

    // MARK: - Content

    private var actions: GameActions {
        GameActions(
            launch: launch,
            open: { game in
                if tapOpensDetails { detailGame = game } else { launch(game) }
            },
            details: { detailGame = $0 },
            edit: { sheet = .edit($0) },
            delete: delete,
            toggleFavorite: { game in
                game.isFavorite.toggle()
                try? context.save()
            },
            trailer: { trailerGame = $0 },
            move: move
        )
    }

    /// Drops the dragged game on the target's spot in All Games and saves the new order.
    private func move(_ draggedID: String, onto target: Game) {
        var ordered = allGames
        guard let from = ordered.firstIndex(where: { $0.uuid.uuidString == draggedID }),
              let to = ordered.firstIndex(where: { $0.uuid == target.uuid }),
              from != to else { return }
        let dragged = ordered.remove(at: from)
        ordered.insert(dragged, at: to)
        withAnimation(.snappy) {
            for (index, game) in ordered.enumerated() where game.sortOrder != index {
                game.sortOrder = index
            }
        }
        try? context.save()
    }

    @ViewBuilder
    private var content: some View {
        let active = sheet == nil && detailGame == nil && trailerGame == nil
        let tabGames = tab.filter(allGames)

        if allGames.isEmpty {
            EmptyStateView(tab: .all) { sheet = .add }
        } else {
            switch layout {
            case .carousel:
                if tabGames.isEmpty {
                    EmptyStateView(tab: tab) { sheet = .add }
                } else {
                    CarouselView(games: tabGames, focused: $focusedGame, isActive: active, actions: actions,
                                 bannerMode: bannerMode, previews: previewsAllowed && detailGame == nil,
                                 canReorder: tab == .all)
                }
            case .library:
                LibraryView(allGames: allGames, tab: $tab, showSidebar: sizeClass != .compact,
                            focused: $focusedGame, isActive: active, actions: actions)
            case .hero:
                HeroView(allGames: allGames, focused: $focusedGame, isActive: active, actions: actions)
            case .split:
                if tabGames.isEmpty {
                    EmptyStateView(tab: tab) { sheet = .add }
                } else {
                    SplitListView(games: tabGames, focused: $focusedGame, isActive: active, actions: actions,
                                  canReorder: tab == .all)
                }
            }
        }
    }

    // MARK: - Top bar

    @ViewBuilder
    private var topBar: some View {
        if sizeClass == .compact {
            VStack(spacing: 12) {
                HStack {
                    logo
                    Spacer()
                    toolbarButtons
                }
                if showsTabPicker { tabPicker }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        } else {
            HStack(spacing: 16) {
                logo
                Spacer()
                if showsTabPicker {
                    tabPicker.frame(width: 440)
                    Spacer()
                }
                toolbarButtons
            }
            .padding(.horizontal, 28)
            .padding(.top, 16)
        }
    }

    private var logo: some View {
        HStack(spacing: 8) {
            Image(systemName: "gamecontroller.fill")
                .font(.title2)
                .foregroundStyle(Theme.accentGradient)
            Text("IG ARCADE")
                .font(.system(size: 24, weight: .black, design: .rounded))
                .tracking(1.5)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private var tabPicker: some View {
        Picker("Section", selection: $tab) {
            ForEach(HomeTab.allCases) { tab in
                Text(tab.title).tag(tab)
            }
        }
        .pickerStyle(.segmented)
    }

    private var toolbarButtons: some View {
        HStack(spacing: 10) {
            if let gameOfTheDay {
                GlassIconButton(symbol: "sparkles", label: "Game of the Day: \(gameOfTheDay.name)") {
                    detailGame = gameOfTheDay
                }
            }

            Menu {
                Picker("Interface", selection: $layoutRaw) {
                    ForEach(LayoutMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.icon).tag(mode.rawValue)
                    }
                }
            } label: {
                Image(systemName: layout.icon)
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 30, height: 30)
            }
            .menuStyle(.button)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Interface")

            GlassIconButton(symbol: "plus", label: "Add game") { sheet = .add }
            GlassIconButton(symbol: "gearshape.fill", label: "Settings") { sheet = .settings }
        }
    }

    // MARK: - Actions

    private func launch(_ game: Game) {
        guard game.hasLaunchMethod else {
            detailGame = nil
            sheet = .edit(game)
            return
        }
        AmbientAudio.shared.click(high: true)
        game.lastPlayed = .now
        game.playCount += 1
        try? context.save()
        PreviewPlayer.shared.suspend()
        Launcher.launch(game, direct: directLaunch, openURL: openURL)
    }

    private func delete(_ game: Game) {
        if focusedGame?.persistentModelID == game.persistentModelID { focusedGame = nil }
        if detailGame?.persistentModelID == game.persistentModelID { detailGame = nil }
        PreviewPlayer.shared.stop()
        MediaStore.deleteVideo(named: game.localVideoName)
        context.delete(game)
        try? context.save()
    }

    // MARK: - Controller (navigation, A and Y are handled by each layout)

    private func handle(_ input: ControllerInput) {
        if detailGame != nil || trailerGame != nil { return }
        if sheet != nil {
            if input == .b { sheet = nil }
            return
        }
        switch input {
        case .x: sheet = .add
        case .menu: sheet = .settings
        case .leftShoulder: switchTab(by: -1)
        case .rightShoulder: switchTab(by: 1)
        default: break
        }
    }

    private func switchTab(by delta: Int) {
        let tabs = HomeTab.allCases
        guard let index = tabs.firstIndex(of: tab) else { return }
        tab = tabs[(index + delta + tabs.count) % tabs.count]
    }
}
