import SwiftUI
import SwiftData

enum ActiveSheet: Identifiable {
    case add
    case edit(Game)
    case settings
    /// Folder editor: an existing folder, or a new one (optionally with a game already in it).
    case folder(GameFolder?, Game?)

    var id: String {
        switch self {
        case .add: return "add"
        case .edit(let game): return "edit-\(game.uuid.uuidString)"
        case .settings: return "settings"
        case .folder(let folder, _): return "folder-\(folder?.id ?? "new")"
        }
    }
}

struct HomeView: View {
    @Environment(\.uiScale) private var ui
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppSettings.statusBar) private var statusBar = true
    @EnvironmentObject private var controller: ControllerManager

    @Query(sort: Game.librarySort) private var allGames: [Game]
    @Query(sort: [SortDescriptor(\GameFolder.sortOrder), SortDescriptor(\GameFolder.createdAt)]) private var folders: [GameFolder]
    @Query private var logos: [PlatformLogo]

    @AppStorage(AppSettings.layoutMode) private var layoutRaw = LayoutMode.carousel.rawValue
    @AppStorage(AppSettings.showControllerHints) private var showHints = true
    @AppStorage(AppSettings.backgroundStyle) private var backgroundRaw = BackgroundStyle.screenshot.rawValue
    @AppStorage(AppSettings.directLaunch) private var directLaunch = true
    @AppStorage(AppSettings.autoPreviews) private var autoPreviews = false
    @AppStorage(AppSettings.ambientEffects) private var ambientEffects = true
    @AppStorage(AppSettings.effectStyle) private var effectStyleRaw = EffectStyle.particles.rawValue
    @State private var isLandscape = true
    /// Top safe area: on iPhones with a notch or Dynamic Island it stays about 50–62 points
    /// even with the status bar hidden, which left a big empty strip above the top bar.
    @State private var topInset: CGFloat = 0
    @Namespace private var tabNamespace
    @AppStorage(AppSettings.effectCoverColors) private var effectCoverColors = true
    @AppStorage(AppSettings.animationIntensity) private var intensityRaw = AnimationIntensity.full.rawValue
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
    @State private var filter: LibraryFilter = .all
    @State private var searchText = ""
    @State private var showSearch = false
    @FocusState private var searchFocused: Bool
    @State private var sheet: ActiveSheet?
    @State private var detailGame: Game?
    @State private var trailerGame: Game?
    @State private var showSettings = false
    /// The game the current layout has selected; drives the background and preview.
    @State private var focusedGame: Game?
    /// Bumped when the detail screen closes so the home preview restarts.
    @State private var previewToken = 0
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var showStats = false

    private var layout: LayoutMode { LayoutMode(rawValue: layoutRaw) ?? .carousel }

    /// The folder chosen in the filter bar, for its theme.
    private var activeFolder: GameFolder? {
        if case .folder(let id) = filter { return folders.first { $0.id == id } }
        return nil
    }

    private var themeEffects: Bool {
        guard let folder = activeFolder, !folder.effectRaw.isEmpty else { return ambientEffects }
        return folder.effectRaw != "none"
    }

    private var themeEffectStyle: EffectStyle {
        if let folder = activeFolder, let style = EffectStyle(rawValue: folder.effectRaw) { return style }
        return EffectStyle(rawValue: effectStyleRaw) ?? .particles
    }

    private var themeEffectColors: [Color]? {
        guard let folder = activeFolder, folder.effectInFolderColor else { return nil }
        return [folder.color, folder.color.mix(with: .white, by: 0.35), folder.color.mix(with: .black, by: 0.2)]
    }

    private var intensity: Double {
        AnimationIntensity.effective(intensityRaw, reduceMotion: reduceMotion)
    }


    /// Games after the folder/platform filter (before the All/Recent/... tab).
    private var filteredGames: [Game] {
        let query = searchText.trimmed
        let base = filterGames
        guard !query.isEmpty else { return base }
        return base.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.platform.localizedCaseInsensitiveContains(query) }
    }

    private var filterGames: [Game] {
        switch filter {
        case .all:
            return allGames
        case .folder(let id):
            return allGames.filter { $0.folderIDs.contains(id) }
        case .platform(let name):
            return allGames.filter { Platforms.key(Platforms.group($0.platform)) == Platforms.key(name) }
        }
    }

    /// Platforms used in the library, most games first.
    private var platforms: [String] {
        var counts: [String: (name: String, count: Int)] = [:]
        for game in allGames {
            let name = Platforms.group(game.platform)
            guard !name.isEmpty else { continue }
            let key = Platforms.key(name)
            counts[key] = (counts[key]?.name ?? name, (counts[key]?.count ?? 0) + 1)
        }
        return counts.values.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }.map(\.name)
    }

    private var logoImages: [String: UIImage] {
        var result: [String: UIImage] = [:]
        for logo in logos {
            if let image = MediaStore.image(data: logo.imageData, key: "logo-\(logo.key)", maxPixel: 128) {
                result[logo.key] = image
            }
        }
        return result
    }

    /// The hero layout has its own shelves, and the library has its own sidebar on wide screens.
    private var showsTabPicker: Bool {
        switch layout {
        case .carousel, .split, .showcase: return true
        case .library: return sizeClass == .compact
        case .hero: return false
        }
    }

    var body: some View {
        ZStack {
            ArcadeBackground(game: layout == .library ? nil : focusedGame,
                             style: BackgroundStyle(rawValue: backgroundRaw) ?? .screenshot,
                             previews: previewsAllowed && layout != .library && layout != .showcase && !bannerMode && detailGame == nil,
                             effects: themeEffects,
                             intensity: intensity,
                             previewToken: previewToken,
                             effectStyle: themeEffectStyle,
                             effectCoverColors: effectCoverColors,
                             effectColors: themeEffectColors,
                             effectsPaused: lowPower || trailerGame != nil || detailGame != nil)
                .animation(.easeInOut(duration: 0.6), value: filter)
                .onGeometryChange(for: Bool.self, of: { $0.size.width > $0.size.height }) { isLandscape = $0 }

            VStack(spacing: 0) {
                topBar
                if !allGames.isEmpty {
                    FilterBar(folders: folders, platforms: platforms, filter: $filter,
                              onNewFolder: { sheet = .folder(nil, nil) },
                              onEditFolder: { sheet = .folder($0, nil) },
                              onDeleteFolder: deleteFolder)
                        .padding(.top, 8)
                }
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(layout)
                    .transition(.opacity)
                    .fullScreenCover(item: $trailerGame, onDismiss: { previewToken += 1 }) { game in
                        // From the Showcase panel: back to the small player without starting over.
                        FullscreenVideoView(game: game, onPlayGame: launch,
                                            keepPlayingOnClose: layout == .showcase, canShrink: layout == .showcase)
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
            .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.top }) { topInset = $0 }
        }
        .environment(\.platformLogos, logoImages)
        .tint(GamePalette.colors(for: focusedGame).first ?? Theme.accent)
        .environment(\.artworkTint, GamePalette.buttonColor(for: focusedGame))
        .sheet(item: $sheet) { item in
            Group {
                switch item {
                case .add:
                    GameEditorView(game: nil)
                case .edit(let game):
                    GameEditorView(game: game)
                case .settings:
                    SettingsView()
                        .environmentObject(controller)
                case .folder(let folder, let game):
                    FolderEditorView(folder: folder, preselected: game, onDelete: deleteFolder)
                }
            }
            .environment(\.platformLogos, logoImages)
        }
        .fullScreenCover(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(controller)
                .environment(\.platformLogos, logoImages)
        }
        .fullScreenCover(item: $detailGame, onDismiss: {
            // The detail screen's trailer stops when it closes.
            PreviewPlayer.shared.stop()
            previewToken += 1
        }) { game in
            GameDetailView(game: game, actions: actions)
                .environmentObject(controller)
                .environment(\.platformLogos, logoImages)
        }
        .onReceive(controller.events) { handle($0) }
        .statusBarHidden(statusBar)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { PlaySession.markAway() }
            if phase == .active { recordPlayTime() }
        }
        .onAppear { recordPlayTime() }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: DispatchQueue.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task {
            // Keep the image cache small (and remove the big originals older versions kept).
            await Task.detached(priority: .background) { MediaStore.cleanUpOldCache() }.value
            // Once per start: remove media files that no game uses.
            // Read straight from the database; skip entirely if that fails, so nothing in use is deleted.
            guard let stored = try? context.fetch(FetchDescriptor<Game>()) else { return }
            let videos = Set(stored.map(\.localVideoName).filter { !$0.isEmpty })
            let shots = Set(stored.flatMap(\.screenshotURLs))
            let themes = Set(stored.map(\.localThemeName).filter { !$0.isEmpty })
            // An empty library (still loading, or a failed read) never deletes anything.
            guard !stored.isEmpty else { return }
            await Task.detached(priority: .background) {
                MediaStore.removeOrphans(videoNames: videos, screenshotRefs: shots)
                MediaStore.removeOrphanThemes(keeping: themes)
            }.value
        }
        .onChange(of: focusedGame?.uuid) {
            AmbientAudio.shared.click()
            updateThemeSong()
        }
        .onChange(of: detailGame == nil) { updateThemeSong() }
        .onChange(of: layoutRaw) { updateThemeSong() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { ThemePlayer.shared.stop() } else { updateThemeSong() }
        }
    }

    /// Plays the selected game's theme song, unless its trailer is about to play (they never play together).
    private func updateThemeSong() {
        guard let game = focusedGame, scenePhase == .active, trailerGame == nil else {
            ThemePlayer.shared.stop()
            return
        }
        let trailerPlays = previewsAllowed && layout != .library
            && (game.videoURL != nil || (layout == .showcase && game.youTubeID != nil))
        ThemePlayer.shared.select(game, trailerWillPlay: trailerPlays)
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
            move: move,
            folders: folders,
            toggleFolder: { game, folder in
                if game.folderIDs.contains(folder.id) {
                    game.folderIDs.removeAll { $0 == folder.id }
                } else {
                    game.folderIDs.append(folder.id)
                }
                try? context.save()
            },
            newFolder: { game in
                detailGame = nil
                sheet = .folder(nil, game)
            }
        )
    }

    /// Removes the folder; its games stay in the library.
    private func deleteFolder(_ folder: GameFolder) {
        let id = folder.id
        for game in allGames where game.folderIDs.contains(id) {
            game.folderIDs.removeAll { $0 == id }
        }
        if filter == .folder(id) { filter = .all }
        context.delete(folder)
        try? context.save()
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
        let active = sheet == nil && detailGame == nil && trailerGame == nil && !showSettings
        let shown = filteredGames
        let tabGames = tab.filter(shown)

        if allGames.isEmpty {
            EmptyStateView(tab: .all) { sheet = .add }
        } else if shown.isEmpty {
            filterEmpty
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
                LibraryView(allGames: shown, tab: $tab, showSidebar: sizeClass != .compact,
                            focused: $focusedGame, isActive: active, actions: actions)
            case .hero:
                HeroView(allGames: shown, focused: $focusedGame, isActive: active, actions: actions)
            case .split:
                if tabGames.isEmpty {
                    EmptyStateView(tab: tab) { sheet = .add }
                } else {
                    SplitListView(games: tabGames, focused: $focusedGame, isActive: active, actions: actions,
                                  canReorder: tab == .all)
                }
            case .showcase:
                if tabGames.isEmpty {
                    EmptyStateView(tab: tab) { sheet = .add }
                } else {
                    ShowcaseView(games: tabGames, focused: $focusedGame, isActive: active, actions: actions,
                                 canReorder: tab == .all, previews: previewsAllowed && detailGame == nil && trailerGame == nil,
                                 previewToken: previewToken, playerAllowed: detailGame == nil && trailerGame == nil)
                }
            }
        }
    }

    @ViewBuilder
    private var filterEmpty: some View {
        switch searchText.trimmed.isEmpty ? filter : .all {
        case .folder(let id):
            let folder = folders.first { $0.id == id }
            FilterEmptyView(title: "\(folder?.name ?? "This folder") is empty",
                            message: "Add games to this folder, or use Folders in a game's menu.",
                            actionTitle: "Add games") {
                sheet = .folder(folder, nil)
            }
        case .platform(let name):
            FilterEmptyView(title: "No \(name) games",
                            message: "Set a game's platform in Edit to show it here.",
                            actionTitle: nil) {}
        case .all:
            FilterEmptyView(title: "No results",
                            message: "No games match \"\(searchText.trimmed)\".",
                            actionTitle: "Clear search") {
                searchText = ""
            }
        }
    }

    // MARK: - Top bar

    /// Sizes for the top bar: tabs are the biggest, then the filter chips, then the clock.
    private var metrics: TopBarMetrics { TopBarMetrics(landscape: isLandscape, scale: ui) }

    @ViewBuilder
    private var topBar: some View {
        let m = metrics
        if sizeClass == .compact {
            VStack(spacing: 12) {
                TopBarLayout(spacing: 8) {
                    logo
                    if statusBar { statusPill(m).layoutValue(key: TopBarRoleKey.self, value: .status) }
                    toolbarButtons(m).layoutValue(key: TopBarRoleKey.self, value: .trailing)
                }
                if showSearch { searchField }
                if showsTabPicker { tabPicker(m, fill: true) }
            }
            .padding(.horizontal, 20)
            .padding(.top, compactTopPadding)
        } else {
            VStack(spacing: 12) {
                // Landscape: one row, tabs with a fixed width right after the logo (narrower on smaller iPads).
                // Portrait (or not enough room): the tabs get their own full-width row.
                ViewThatFits(in: .horizontal) {
                    TopBarLayout(spacing: 16, centered: false) {
                        logo
                        if showsTabPicker { tabPicker(m, segment: 150 * ui).layoutValue(key: TopBarRoleKey.self, value: .center) }
                        if statusBar { statusPill(m).layoutValue(key: TopBarRoleKey.self, value: .status) }
                        toolbarButtons(m).layoutValue(key: TopBarRoleKey.self, value: .trailing)
                    }
                    TopBarLayout(spacing: 12, centered: false) {
                        logo
                        if showsTabPicker { tabPicker(m, segment: 112 * ui, smaller: true).layoutValue(key: TopBarRoleKey.self, value: .center) }
                        if statusBar { statusPill(m).layoutValue(key: TopBarRoleKey.self, value: .status) }
                        toolbarButtons(m).layoutValue(key: TopBarRoleKey.self, value: .trailing)
                    }
                    VStack(spacing: 12) {
                        TopBarLayout(spacing: 8) {
                            logo
                            if statusBar { statusPill(m).layoutValue(key: TopBarRoleKey.self, value: .status) }
                            toolbarButtons(m).layoutValue(key: TopBarRoleKey.self, value: .trailing)
                        }
                        if showsTabPicker { tabPicker(m, fill: true) }
                    }
                }
                if showSearch { searchField }
            }
            .padding(.horizontal, 28)
            .padding(.top, 16)
        }
    }

    /// iPhone: with the status bar hidden, the safe area still reserves the whole status bar
    /// height, but the notch / Dynamic Island ends about 14 points above it. Move the top bar
    /// up to just under the island instead of leaving that strip empty.
    private var compactTopPadding: CGFloat {
        guard statusBar, !isLandscape, topInset >= 40 else { return 8 }
        return -8
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search games or platforms", text: $searchText)
                .focused($searchFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var logo: some View {
        HStack(spacing: 8) {
            Image(systemName: "gamecontroller.fill")
                .font(.title2)
                .foregroundStyle(.tint)
            Text("IG ARCADE")
                .font(.system(size: (24) * ui, weight: .black, design: .rounded))
                .tracking(1.5)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    /// The main navigation: All Games, Favourites, Recent, Most Played.
    private func tabPicker(_ m: TopBarMetrics, fill: Bool = false, segment: CGFloat? = nil, smaller: Bool = false) -> some View {
        HStack(spacing: 4) {
            ForEach(HomeTab.allCases) { item in
                let selected = tab == item
                Button {
                    withAnimation(.snappy) { tab = item }
                } label: {
                    Text(item.title)
                        .font(.system(size: smaller ? m.tabFont - 2 : m.tabFont, weight: selected ? .bold : .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(selected ? Color.white : Color.white.opacity(0.75))
                        .padding(.horizontal, segment != nil ? 4 : (fill ? 8 : 18))
                        .frame(width: segment)
                        .frame(maxWidth: fill ? .infinity : nil)
                        .frame(height: m.tabHeight - 8)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(Color.white.opacity(0.22))
                                    .matchedGeometryEffect(id: "tab", in: tabNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .glassEffect(.regular, in: .capsule)
    }

    /// Clock and batteries: the same height as the icon buttons, time first.
    private func statusPill(_ m: TopBarMetrics) -> some View {
        StatusCluster(height: m.button, fontSize: m.statusFont)
            .fixedSize()
            .id(controller.isConnected)
    }

    private func toolbarButtons(_ m: TopBarMetrics) -> some View {
        HStack(spacing: 10) {
            GlassIconButton(symbol: showSearch ? "xmark" : "magnifyingglass", label: showSearch ? "Close search" : "Search games",
                            size: m.button, iconSize: m.buttonIcon, white: true) {
                withAnimation(.snappy) {
                    showSearch.toggle()
                    if showSearch { searchFocused = true } else { searchText = "" }
                }
            }

            GlassIconButton(symbol: "chart.bar.fill", label: "Stats", size: m.button, iconSize: m.buttonIcon, white: true) { showStats = true }
                .sheet(isPresented: $showStats) {
                    NavigationStack {
                        StatsView()
                            .navigationTitle("Stats")
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { showStats = false }
                                }
                            }
                    }
                    .environment(\.platformLogos, logoImages)
                }
            // The main action, so it's the only filled button.
            Menu {
                Button("New game", systemImage: "gamecontroller.fill") { sheet = .add }
                Button("New folder", systemImage: "folder.badge.plus") { sheet = .folder(nil, nil) }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: m.buttonIcon, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: m.button - 14, height: m.button - 14)
            }
            .menuStyle(.button)
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Add")
            .help("New game or folder")
            GlassIconButton(symbol: "gearshape.fill", label: "Settings", size: m.button, iconSize: m.buttonIcon, white: true) { showSettings = true }
        }
    }

    // MARK: - Actions

    private func launch(_ game: Game) {
        guard game.hasLaunchMethod else {
            detailGame = nil
            sheet = .edit(game)
            return
        }
        AmbientAudio.shared.whoosh()
        ThemePlayer.shared.stop()
        game.lastPlayed = .now
        game.playCount += 1
        try? context.save()
        PlaySession.started(game)
        PreviewPlayer.shared.suspend()
        Launcher.launch(game, direct: directLaunch, openURL: openURL)
        // If no app opened (IG Arcade is still on screen), un-pause the preview.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if UIApplication.shared.applicationState == .active {
                PreviewPlayer.shared.resume()
                PlaySession.cancel()
            }
        }
    }

    /// Adds the time since a game was launched, once IG Arcade is back on screen.
    private func recordPlayTime() {
        guard let session = PlaySession.finish(),
              let game = allGames.first(where: { $0.uuid == session.game }) else { return }
        game.playSeconds += session.seconds
        try? context.save()
    }

    private func delete(_ game: Game) {
        if focusedGame?.persistentModelID == game.persistentModelID { focusedGame = nil }
        if detailGame?.persistentModelID == game.persistentModelID { detailGame = nil }
        PreviewPlayer.shared.stop()
        MediaStore.deleteVideo(named: game.localVideoName)
        game.screenshotURLs.forEach(MediaStore.deleteScreenshot)
        context.delete(game)
        try? context.save()
    }

    // MARK: - Controller (navigation, A and Y are handled by each layout)

    private func handle(_ input: ControllerInput) {
        if showSettings {
            if input == .b { showSettings = false }
            return
        }
        if detailGame != nil || trailerGame != nil { return }
        if sheet != nil {
            if input == .b { sheet = nil }
            return
        }
        switch input {
        case .x: sheet = .add
        case .menu: showSettings = true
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
