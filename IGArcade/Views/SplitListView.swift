import SwiftUI
import SwiftData

/// Layout D: handheld-console style list on the left, large detail panel on the right.
struct SplitListView: View {
    @Environment(\.uiScale) private var ui
    let games: [Game]
    @Binding var focused: Game?
    let isActive: Bool
    let actions: GameActions
    var canReorder: Bool = false

    @EnvironmentObject private var controller: ControllerManager
    @Environment(\.artworkTint) private var artworkTint
    @State private var selectedIndex = 0

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > 600 {
                HStack(spacing: 20) {
                    list.frame(width: min(geo.size.width * 0.42, 420 * ui))
                    if let game = games[safe: selectedIndex] {
                        detail(game, coverHeight: min(geo.size.height * 0.55, 340 * ui))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            } else {
                VStack(spacing: 12) {
                    if let game = games[safe: selectedIndex] {
                        compactDetail(game)
                    }
                    list
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .onAppear { focused = games[safe: selectedIndex] }
        .onChange(of: selectedIndex) { focused = games[safe: selectedIndex] }
        .onChange(of: games.map(\.persistentModelID)) { reselect() }
        .onReceive(controller.events) { handle($0) }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(Array(games.enumerated()), id: \.element.persistentModelID) { index, game in
                        row(game, selected: index == selectedIndex)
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
                .padding(8)
            }
            // New list (tab, folder, platform, search): start a fresh scroll view at the selected game.
            .id(games.map(\.uuid))
            .onAppear { proxy.scrollTo(selectedIndex, anchor: .center) }
            .onChange(of: selectedIndex) { _, newValue in
                withAnimation(.snappy) { proxy.scrollTo(newValue, anchor: .center) }
            }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }

    private func row(_ game: Game, selected: Bool) -> some View {
        HStack(spacing: 12) {
            CoverTile(game: game, isSelected: false, cornerRadius: 8)
                .frame(width: 40, height: 53)
            VStack(alignment: .leading, spacing: 2) {
                Text(game.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(game.playSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if selected {
                Image(systemName: "play.fill")
                    .font(.caption)
                    .foregroundStyle(.tint)
            }
        }
        .padding(8)
        .background(selected ? artworkTint.opacity(0.6) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
        .animation(.snappy, value: selected)
    }

    private func detail(_ game: Game, coverHeight: CGFloat) -> some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            CoverTile(game: game, isSelected: true)
                .frame(width: coverHeight * 0.75, height: coverHeight)
                .id(game.persistentModelID)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            Text(game.name)
                .font(.system(size: (30) * ui, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Text(game.playSummary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            playButton(game)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .animation(.snappy, value: game.persistentModelID)
    }

    private func compactDetail(_ game: Game) -> some View {
        HStack(spacing: 14) {
            CoverTile(game: game, isSelected: true, cornerRadius: 12)
                .frame(width: 72, height: 96)
            VStack(alignment: .leading, spacing: 4) {
                Text(game.name)
                    .font(.title3.bold())
                    .lineLimit(1)
                Text(game.playSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                playButton(game).padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private func playButton(_ game: Game) -> some View {
        ViewThatFits(in: .horizontal) {
            playRow(game, iconOnly: false)
            playRow(game, iconOnly: true)
        }
    }

    private func playRow(_ game: Game, iconOnly: Bool) -> some View {
        HStack(spacing: 10) {
            Button {
                actions.launch(game)
            } label: {
                Label("Play", systemImage: "play.fill")
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.glassProminent)
            .tint(GamePalette.buttonColor(for: game))
            TrailerButton(game: game, action: actions.trailer, iconOnly: iconOnly)
            GlassIconButton(symbol: "info", label: "Details") { actions.details(game) }
        }
    }

    private func handle(_ input: ControllerInput) {
        guard isActive, !games.isEmpty else { return }
        switch input {
        case .up, .left: selectedIndex = max(0, selectedIndex - 1)
        case .down, .right: selectedIndex = min(games.count - 1, selectedIndex + 1)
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
