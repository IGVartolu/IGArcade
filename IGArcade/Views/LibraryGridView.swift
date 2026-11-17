import SwiftUI

/// Scrollable library grid of portrait covers.
struct LibraryGridView: View {
    let games: [Game]
    @Binding var selectedIndex: Int
    /// Highlight the selected cover (only useful with a controller).
    let showSelection: Bool
    /// Reports the current column count so the controller can move up and down.
    @Binding var columns: Int
    let onLaunch: (Game) -> Void
    let onEdit: (Game) -> Void
    let onDelete: (Game) -> Void

    var body: some View {
        GeometryReader { geo in
            let count = max(2, Int((geo.size.width - 32) / 170))

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: count), spacing: 22) {
                        ForEach(Array(games.enumerated()), id: \.element.persistentModelID) { index, game in
                            VStack(spacing: 8) {
                                CoverTile(game: game, isSelected: showSelection && index == selectedIndex, cornerRadius: 18)
                                    .aspectRatio(0.75, contentMode: .fit)
                                    .scaleEffect(showSelection && index == selectedIndex ? 1.04 : 1.0)
                                Text(game.name)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .id(index)
                            .onTapGesture {
                                selectedIndex = index
                                onLaunch(game)
                            }
                            .contextMenu {
                                Button("Play", systemImage: "play.fill") { onLaunch(game) }
                                Button("Edit", systemImage: "pencil") { onEdit(game) }
                                Button("Delete", systemImage: "trash", role: .destructive) { onDelete(game) }
                            }
                        }
                    }
                    .padding(16)
                    .animation(.snappy, value: selectedIndex)
                }
                .onChange(of: selectedIndex) { _, newValue in
                    guard showSelection else { return }
                    withAnimation(.snappy) { proxy.scrollTo(newValue, anchor: .center) }
                }
            }
            .onAppear { columns = count }
            .onChange(of: count) { _, newValue in columns = newValue }
        }
    }
}
