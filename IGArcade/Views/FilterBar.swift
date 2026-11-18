import SwiftUI
import SwiftData

/// Row of chips under the top bar: your folders, then the platforms in your library.
/// Inactive chips are neutral glass with only a coloured icon; the active chip is filled
/// (folders with the artwork colour, platforms with the platform colour). Tap it again to show all games.
struct FilterBar: View {
    let folders: [GameFolder]
    let platforms: [String]
    @Binding var filter: LibraryFilter
    let onNewFolder: () -> Void
    let onEditFolder: (GameFolder) -> Void
    let onDeleteFolder: (GameFolder) -> Void

    @Environment(\.artworkTint) private var artworkTint
    @Environment(\.platformLogos) private var logos

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(folders) { folder in
                    let selected = filter == .folder(folder.id)
                    chip(title: folder.name, selected: selected, fill: artworkTint) {
                        Image(systemName: folder.icon)
                            .foregroundStyle(selected ? Color.white : folder.color)
                    } action: {
                        filter = selected ? .all : .folder(folder.id)
                    }
                    .contextMenu {
                        Button("Edit folder", systemImage: "pencil") { onEditFolder(folder) }
                        Button("Delete folder", systemImage: "trash", role: .destructive) { onDeleteFolder(folder) }
                    }
                }

                chip(title: "Folder", selected: false, fill: artworkTint) {
                    Image(systemName: "plus")
                } action: {
                    onNewFolder()
                }

                if !platforms.isEmpty {
                    Rectangle()
                        .fill(.white.opacity(0.2))
                        .frame(width: 1, height: 24)
                        .padding(.horizontal, 4)
                }

                ForEach(platforms, id: \.self) { platform in
                    let selected = filter == .platform(platform)
                    let style = Platforms.style(for: platform)
                    chip(title: style.short, selected: selected, fill: style.color) {
                        if let logo = logos[Platforms.key(platform)] {
                            Image(uiImage: logo)
                                .resizable()
                                .scaledToFit()
                                .frame(height: 16)
                        } else {
                            Image(systemName: style.symbol)
                                .foregroundStyle(selected ? Color.white : style.light)
                        }
                    } action: {
                        filter = selected ? .all : .platform(platform)
                    }
                    .accessibilityLabel("Show \(platform) games")
                }
            }
            .padding(.vertical, 6)
        }
        .contentMargins(.horizontal, 28, for: .scrollContent)
        .scrollClipDisabled()
        .animation(.snappy, value: filter)
    }

    private func chip<Icon: View>(title: String, selected: Bool, fill: Color,
                                  @ViewBuilder icon: () -> Icon,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                icon()
                Text(title)
                    .lineLimit(1)
                if selected {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .opacity(0.8)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(selected ? Color.white : Color.white.opacity(0.85))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                if selected {
                    Capsule().fill(fill)
                }
            }
            .glassEffect(.regular, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Shown when a folder, platform or search has no games.
struct FilterEmptyView: View {
    @Environment(\.uiScale) private var ui
    let title: String
    let message: String
    let actionTitle: String?
    let action: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: (54) * ui, weight: .light))
                .foregroundStyle(.tint)
            Text(title).font(.title2.bold())
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            if let actionTitle {
                Button(actionTitle, action: action)
                    .buttonStyle(.glassProminent)
            }
        }
        .padding(32)
        .glassEffect(.regular, in: .rect(cornerRadius: 32))
        .padding()
    }
}
