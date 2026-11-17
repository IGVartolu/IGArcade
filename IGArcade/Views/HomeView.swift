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

    @State private var tab: HomeTab = .all
    @State private var selectedIndex = 0
    @State private var sheet: ActiveSheet?
    @State private var gridColumns = 4

    private var layout: LayoutMode { LayoutMode(rawValue: layoutRaw) ?? .carousel }

    private var games: [Game] {
        switch tab {
        case .all:
            return allGames
        case .recent:
            return allGames
                .filter { $0.lastPlayed != nil }
                .sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
        }
    }

    private var selectedGame: Game? { games[safe: selectedIndex] }

    var body: some View {
        let list = games

        ZStack {
            ArcadeBackground(game: layout == .carousel ? selectedGame : nil)

            VStack(spacing: 0) {
                topBar

                Group {
                    if list.isEmpty {
                        EmptyStateView(tab: tab) { sheet = .add }
                    } else if layout == .carousel {
                        CarouselView(
                            games: list,
                            selectedIndex: $selectedIndex,
                            onLaunch: launch,
                            onEdit: { sheet = .edit($0) },
                            onDelete: delete
                        )
                    } else {
                        LibraryGridView(
                            games: list,
                            selectedIndex: $selectedIndex,
                            showSelection: controller.isConnected,
                            columns: $gridColumns,
                            onLaunch: launch,
                            onEdit: { sheet = .edit($0) },
                            onDelete: delete
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if controller.isConnected && showHints {
                    ControllerHintBar()
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: controller.isConnected)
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
        .onChange(of: tab) { selectedIndex = 0 }
        .onChange(of: allGames.count) { clampSelection() }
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
                tabPicker
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        } else {
            HStack(spacing: 16) {
                logo
                Spacer()
                tabPicker.frame(width: 260)
                Spacer()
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
            iconButton(layout == .carousel ? LayoutMode.grid.icon : LayoutMode.carousel.icon) {
                withAnimation(.snappy) {
                    layoutRaw = (layout == .carousel ? LayoutMode.grid : LayoutMode.carousel).rawValue
                }
            }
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
        guard let url = game.launchURL else { return }
        game.lastPlayed = .now
        game.playCount += 1
        try? context.save()
        if tab == .recent { selectedIndex = 0 }
        openURL(url)
    }

    private func delete(_ game: Game) {
        context.delete(game)
        try? context.save()
        clampSelection()
    }

    private func clampSelection() {
        let count = games.count
        if selectedIndex >= count { selectedIndex = max(0, count - 1) }
    }

    // MARK: - Controller

    private func handle(_ input: ControllerInput) {
        if sheet != nil {
            if input == .b { sheet = nil }
            return
        }

        switch input {
        case .left: moveSelection(by: -1)
        case .right: moveSelection(by: 1)
        case .up: if layout == .grid { moveSelection(by: -gridColumns, vertical: true) }
        case .down: if layout == .grid { moveSelection(by: gridColumns, vertical: true) }
        case .a: if let game = selectedGame { launch(game) }
        case .y: if let game = selectedGame { sheet = .edit(game) }
        case .x: sheet = .add
        case .leftShoulder: switchTab(by: -1)
        case .rightShoulder: switchTab(by: 1)
        case .menu: sheet = .settings
        case .b: break
        }
    }

    private func moveSelection(by delta: Int, vertical: Bool = false) {
        let count = games.count
        guard count > 0 else { return }
        let target = selectedIndex + delta
        if vertical {
            if (0..<count).contains(target) {
                selectedIndex = target
            } else if delta > 0 && selectedIndex / gridColumns < (count - 1) / gridColumns {
                // Partly filled last row: jump to the last game.
                selectedIndex = count - 1
            }
        } else {
            selectedIndex = min(max(target, 0), count - 1)
        }
    }

    private func switchTab(by delta: Int) {
        let tabs = HomeTab.allCases
        guard let index = tabs.firstIndex(of: tab) else { return }
        tab = tabs[(index + delta + tabs.count) % tabs.count]
    }
}
