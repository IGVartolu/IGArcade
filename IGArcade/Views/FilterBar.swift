import SwiftUI
import SwiftData

/// Row of chips under the top bar: All, your folders, then the platforms in your library.
struct FilterBar: View {
    let folders: [GameFolder]
    let platforms: [String]
    @Binding var filter: LibraryFilter
    let onNewFolder: () -> Void
    let onEditFolder: (GameFolder) -> Void
    let onDeleteFolder: (GameFolder) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(selected: filter == .all) {
                    Label("All", systemImage: "square.grid.2x2")
                } action: {
                    filter = .all
                }

                ForEach(folders) { folder in
                    chip(selected: filter == .folder(folder.id), tint: folder.color) {
                        Label(folder.name, systemImage: folder.icon)
                    } action: {
                        filter = filter == .folder(folder.id) ? .all : .folder(folder.id)
                    }
                    .contextMenu {
                        Button("Edit folder", systemImage: "pencil") { onEditFolder(folder) }
                        Button("Delete folder", systemImage: "trash", role: .destructive) { onDeleteFolder(folder) }
                    }
                }

                chip(selected: false) {
                    Label("Folder", systemImage: "plus")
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
                    Button {
                        filter = selected ? .all : .platform(platform)
                    } label: {
                        PlatformBadge(platform: platform, large: true)
                            .padding(3)
                            .overlay {
                                Capsule().strokeBorder(selected ? Color.white : .clear, lineWidth: 2)
                            }
                            .opacity(filter == .all || selected ? 1 : 0.6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show \(platform) games")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        }
        .contentMargins(.horizontal, 28, for: .scrollContent)
        .scrollClipDisabled()
        .animation(.snappy, value: filter)
    }

    private func chip<Content: View>(selected: Bool, tint: Color = Theme.accent,
                                     @ViewBuilder label: () -> Content,
                                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label()
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? tint.opacity(0.85) : Color.clear, in: Capsule())
                .glassEffect(.regular, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Shown when a folder or platform filter has no games.
struct FilterEmptyView: View {
    let title: String
    let message: String
    let actionTitle: String?
    let action: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(Theme.accentGradient)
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
