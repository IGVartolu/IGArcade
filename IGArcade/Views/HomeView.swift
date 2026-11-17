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
    @EnvironmentObject private var controller: ControllerManager

    @Query(sort: \Game.createdAt) private var allGames: [Game]

    @AppStorage("layoutMode") private var layoutRaw = LayoutMode.carousel.rawValue
    @AppStorage("showControllerHints") private var showHints = true
    @AppStorage("backgroundStyle") private var backgroundRaw = BackgroundStyle.screenshot.rawValue
    @AppStorage("directLaunch") private var directLaunch = true

    @State private var tab: HomeTab = .all
    @State private var sheet: ActiveSheet?
    /// The game the current layout has selected; drives the blurred background.
    @State private var focusedGame: Game?

    private var layout: LayoutMode { LayoutMode(rawValue: layoutRaw) ?? .carousel }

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
                             style: BackgroundStyle(rawValue: backgroundRaw) ?? .screenshot)

            VStack(spacing: 0) {
                topBar
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(layout)
                    .transition(.opacity)

                if controller.isConnected && showHints {
                    ControllerHintBar()
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: controller.isConnected)
            .animation(.easeInOut(duration: 0.25), value: layout)
        }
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
        .onReceive(controller.events) { handle($0) }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        let actions = GameActions(launch: launch, edit: { sheet = .edit($0) }, delete: delete)
        let active = sheet == nil
        let tabGames = tab.filter(allGames)

        if allGames.isEmpty {
            EmptyStateView(tab: .all) { sheet = .add }
        } else {
            switch layout {
            case .carousel:
                if tabGames.isEmpty {
                    EmptyStateView(tab: tab) { sheet = .add }
                } else {
                    CarouselView(games: tabGames, focused: $focusedGame, isActive: active, actions: actions)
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
                    SplitListView(games: tabGames, focused: $focusedGame, isActive: active, actions: actions)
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
                    tabPicker.frame(width: 340)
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

            iconButton("plus") { sheet = .add }
            iconButton("gearshape.fill") { sheet = .settings }
        }
    }

    private func iconButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }

    // MARK: - Actions

    private func launch(_ game: Game) {
        guard game.hasLaunchMethod else {
            sheet = .edit(game)
            return
        }
        game.lastPlayed = .now
        game.playCount += 1
        try? context.save()
        Launcher.launch(game, direct: directLaunch, openURL: openURL)
    }

    private func delete(_ game: Game) {
        if focusedGame?.persistentModelID == game.persistentModelID { focusedGame = nil }
        context.delete(game)
        try? context.save()
    }

    // MARK: - Controller (navigation and A/Y are handled by each layout)

    private func handle(_ input: ControllerInput) {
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
