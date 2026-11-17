import SwiftUI
import SwiftData

/// Layout A: console-style row of covers. The selected cover is enlarged and centred.
struct CarouselView: View {
    let games: [Game]
    @Binding var focused: Game?
    let isActive: Bool
    let actions: GameActions

    @EnvironmentObject private var controller: ControllerManager
    @State private var selectedIndex = 0

    var body: some View {
        GeometryReader { geo in
            let tileHeight = max(120, min(geo.size.height * 0.55, 440))
            let tileWidth = tileHeight * 0.75

            VStack(spacing: 16) {
                Spacer(minLength: 0)

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 24) {
                            ForEach(Array(games.enumerated()), id: \.element.persistentModelID) { index, game in
                                CoverTile(game: game, isSelected: index == selectedIndex)
                                    .frame(width: tileWidth, height: tileHeight)
                                    .scaleEffect(index == selectedIndex ? 1.0 : 0.8)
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
                            }
                        }
                        .padding(.horizontal, max(0, (geo.size.width - tileWidth) / 2))
                        .frame(height: tileHeight * 1.12)
                        .animation(.spring(response: 0.35, dampingFraction: 0.78), value: selectedIndex)
                    }
                    .onAppear { proxy.scrollTo(selectedIndex, anchor: .center) }
                    .onChange(of: selectedIndex) { _, newValue in
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            proxy.scrollTo(newValue, anchor: .center)
                        }
                    }
                }

                if let game = games[safe: selectedIndex] {
                    VStack(spacing: 6) {
                        Text(game.name)
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(game.playSummary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button {
                            actions.launch(game)
                        } label: {
                            Label("Play", systemImage: "play.fill")
                                .font(.headline)
                                .padding(.horizontal, 22)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .overlay(alignment: .trailing) {
                            GlassIconButton(symbol: "info", label: "Details") { actions.details(game) }
                                .offset(x: 52)
                        }
                        .padding(.top, 6)
                    }
                    .padding(.horizontal)
                }

                Spacer(minLength: 0)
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
