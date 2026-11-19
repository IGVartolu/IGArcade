import SwiftUI
import SwiftData

/// Settings page: every game without a cover or background image, with the online gallery
/// one tap away. "Go through all" opens the gallery for each missing image in turn.
struct ArtworkFixerView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: Game.librarySort) private var games: [Game]

    struct FixItem: Identifiable {
        let game: Game
        let target: ArtworkPickerView.Target
        var id: String { game.uuid.uuidString + target.rawValue }
    }

    @State private var item: FixItem?
    @State private var walking = false
    @State private var moveOn = false
    @State private var skipped: Set<String> = []

    private var missing: [Game] { games.filter { $0.coverData == nil || $0.backdropData == nil } }

    private var missingCount: Int {
        games.reduce(0) { $0 + ($1.coverData == nil ? 1 : 0) + ($1.backdropData == nil ? 1 : 0) }
    }

    var body: some View {
        List {
            if missing.isEmpty {
                ContentUnavailableView("Every game has artwork", systemImage: "checkmark.seal.fill",
                                       description: Text("All games have a cover and a background image."))
            } else {
                Section {
                    Button {
                        skipped = []
                        walking = true
                        advance()
                    } label: {
                        Label("Go through all (\(missingCount.counted("image")))", systemImage: "play.fill")
                            .font(.body.weight(.semibold))
                    }
                } footer: {
                    Text("Opens the gallery for each missing cover and background, one after another. Skip moves to the next one, Cancel stops.")
                }

                Section("Missing artwork (\(missing.count.counted("game")))") {
                    ForEach(missing) { game in
                        HStack(spacing: 12) {
                            CoverTile(game: game, isSelected: false, cornerRadius: 6)
                                .frame(width: 34, height: 45)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(game.name).font(.body.weight(.semibold)).lineLimit(1)
                                if !game.platform.trimmed.isEmpty {
                                    Text(game.platform).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if game.coverData == nil {
                                Button("Cover") { walking = false; item = FixItem(game: game, target: .cover) }
                                    .buttonStyle(.bordered)
                            }
                            if game.backdropData == nil {
                                Button("Background") { walking = false; item = FixItem(game: game, target: .background) }
                                    .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Fix missing artwork")
        .sheet(item: $item, onDismiss: {
            let next = walking && moveOn
            moveOn = false
            if next {
                DispatchQueue.main.async { advance() }
            } else {
                walking = false
            }
        }) { fix in
            ArtworkPickerView(name: fix.game.name, platform: fix.game.platform, target: fix.target,
                              onPick: { data in
                                  apply(data, to: fix)
                                  moveOn = true
                              },
                              onSkip: walking ? {
                                  skipped.insert(fix.id)
                                  moveOn = true
                              } : nil)
        }
    }

    private func advance() {
        for game in missing {
            for target in [ArtworkPickerView.Target.cover, .background] {
                let empty = target == .cover ? game.coverData == nil : game.backdropData == nil
                let candidate = FixItem(game: game, target: target)
                if empty, !skipped.contains(candidate.id) {
                    item = candidate
                    return
                }
            }
        }
        walking = false
    }

    private func apply(_ data: Data, to fix: FixItem) {
        switch fix.target {
        case .cover:
            if let processed = ImageProcessor.coverData(from: data) {
                fix.game.coverData = processed
                GamePalette.invalidate(fix.game)
            }
        case .background:
            if let processed = ImageProcessor.coverData(from: data, maxDimension: 2560) {
                fix.game.backdropData = processed
            }
        }
        try? context.save()
    }
}
