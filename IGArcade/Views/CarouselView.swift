import SwiftUI

/// Console-style row of covers. The selected cover is enlarged and centred.
struct CarouselView: View {
    let games: [Game]
    @Binding var selectedIndex: Int
    let onLaunch: (Game) -> Void
    let onEdit: (Game) -> Void
    let onDelete: (Game) -> Void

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
                                            onLaunch(game)
                                        } else {
                                            selectedIndex = index
                                        }
                                    }
                                    .contextMenu {
                                        Button("Play", systemImage: "play.fill") { onLaunch(game) }
                                        Button("Edit", systemImage: "pencil") { onEdit(game) }
                                        Button("Delete", systemImage: "trash", role: .destructive) { onDelete(game) }
                                    }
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
                        Text(subtitle(for: game))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button {
                            onLaunch(game)
                        } label: {
                            Label("Play", systemImage: "play.fill")
                                .font(.headline)
                                .padding(.horizontal, 22)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .padding(.top, 6)
                    }
                    .padding(.horizontal)
                }

                Spacer(minLength: 0)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func subtitle(for game: Game) -> String {
        guard let last = game.lastPlayed else { return "Never played" }
        let times = game.playCount == 1 ? "1 time" : "\(game.playCount) times"
        return "Played \(times) · \(last.formatted(.relative(presentation: .named)))"
    }
}
