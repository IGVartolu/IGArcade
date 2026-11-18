import SwiftUI
import SwiftData

/// Layout B: sidebar with sections, a search field and a dense cover grid.
struct LibraryView: View {
    @Environment(\.uiScale) private var ui
    let allGames: [Game]
    @Binding var tab: HomeTab
    let showSidebar: Bool
    @Binding var focused: Game?
    let isActive: Bool
    let actions: GameActions

    @EnvironmentObject private var controller: ControllerManager
    @Environment(\.artworkTint) private var artworkTint
    @State private var search = ""

    /// Dragging only in All Games without a search, where the order is yours.
    private var canReorder: Bool { tab == .all && search.trimmed.isEmpty }
    @State private var selectedIndex = 0
    @State private var columns = 4

    private var games: [Game] {
        let base = tab.filter(allGames)
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return base }
        return base.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        let list = games

        HStack(spacing: 0) {
            if showSidebar {
                sidebar
                    .frame(width: 210)
                    .padding(.leading, 20)
                    .padding(.vertical, 12)
            }

            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search games", text: $search)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !search.isEmpty {
                        Button {
                            search = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal, 16)
                .padding(.top, 12)

                if list.isEmpty {
                    Spacer()
                    Text(search.isEmpty ? "No games in \(tab.title)" : "No games match \"\(search)\"")
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    grid(list)
                }
            }
        }
        .onAppear { focused = list[safe: selectedIndex] }
        .onChange(of: selectedIndex) { focused = games[safe: selectedIndex] }
        .onChange(of: list.map(\.persistentModelID)) { reselect() }
        .onReceive(controller.events) { handle($0) }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(HomeTab.allCases) { item in
                Button {
                    tab = item
                } label: {
                    Label(item.title, systemImage: item.icon)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(tab == item ? artworkTint.opacity(0.6) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Text(allGames.count == 1 ? "1 game" : "\(allGames.count) games")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(12)
        }
        .padding(10)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }

    private func grid(_ list: [Game]) -> some View {
        GeometryReader { geo in
            let count = max(2, Int((geo.size.width - 32) / (150 * ui)))

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: count), spacing: 20) {
                        ForEach(Array(list.enumerated()), id: \.element.persistentModelID) { index, game in
                            let selected = controller.isConnected && index == selectedIndex
                            VStack(spacing: 8) {
                                CoverTile(game: game, isSelected: selected, cornerRadius: 16)
                                    .aspectRatio(0.75, contentMode: .fit)
                                    .scaleEffect(selected ? 1.04 : 1.0)
                                Text(game.name)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .id(index)
                            .onTapGesture {
                                selectedIndex = index
                                actions.open(game)
                            }
                            .gameContextMenu(game, actions)
                            .reorderable(game, enabled: canReorder, actions: actions)
                        }
                    }
                    .padding(16)
                    .animation(.snappy, value: selectedIndex)
                }
                // New list (tab, folder, platform, search): start a fresh scroll view at the selected game.
                .id(list.map(\.uuid))
                .onChange(of: selectedIndex) { _, newValue in
                    guard controller.isConnected else { return }
                    withAnimation(.snappy) { proxy.scrollTo(newValue, anchor: .center) }
                }
            }
            .onAppear { columns = count }
            .onChange(of: count) { _, newValue in columns = newValue }
        }
    }

    private func handle(_ input: ControllerInput) {
        guard isActive else { return }
        let count = games.count
        guard count > 0 else { return }
        switch input {
        case .left: selectedIndex = max(0, selectedIndex - 1)
        case .right: selectedIndex = min(count - 1, selectedIndex + 1)
        case .up:
            if selectedIndex - columns >= 0 { selectedIndex -= columns }
        case .down:
            if selectedIndex + columns < count {
                selectedIndex += columns
            } else if selectedIndex / columns < (count - 1) / columns {
                selectedIndex = count - 1
            }
        case .a: if let game = games[safe: selectedIndex] { actions.launch(game) }
        case .y: if let game = games[safe: selectedIndex] { actions.details(game) }
        default: break
        }
    }

    private func reselect() {
        let list = games
        if let focused, let index = list.firstIndex(where: { $0.persistentModelID == focused.persistentModelID }) {
            selectedIndex = index
        } else {
            selectedIndex = min(selectedIndex, max(list.count - 1, 0))
        }
        focused = list[safe: selectedIndex]
    }
}
