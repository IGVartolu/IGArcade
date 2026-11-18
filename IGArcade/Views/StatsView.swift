import SwiftUI
import SwiftData

/// Settings page: play time and launches across the library.
struct StatsView: View {
    @Query(sort: Game.librarySort) private var games: [Game]

    private var totalSeconds: Double { games.reduce(0) { $0 + $1.playSeconds } }
    private var totalLaunches: Int { games.reduce(0) { $0 + $1.playCount } }
    private var played: [Game] { games.filter { $0.playCount > 0 || $0.playSeconds > 0 } }

    private var mostPlayed: [Game] {
        played.sorted { $0.playSeconds != $1.playSeconds ? $0.playSeconds > $1.playSeconds : $0.playCount > $1.playCount }
    }

    private var recent: [Game] {
        games.filter { $0.lastPlayed != nil }
            .sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
    }

    private var byPlatform: [(name: String, seconds: Double, launches: Int)] {
        var result: [String: (name: String, seconds: Double, launches: Int)] = [:]
        for game in played {
            let name = Platforms.group(game.platform).isEmpty ? "No platform" : Platforms.group(game.platform)
            let key = Platforms.key(name)
            let old = result[key] ?? (name, 0, 0)
            result[key] = (old.name, old.seconds + game.playSeconds, old.launches + game.playCount)
        }
        return result.values.sorted { $0.seconds != $1.seconds ? $0.seconds > $1.seconds : $0.launches > $1.launches }
    }

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    tile("Play time", icon: "hourglass", value: Game.durationText(totalSeconds))
                    tile("Launches", icon: "play.circle.fill", value: "\(totalLaunches)")
                    tile("Games played", icon: "gamecontroller.fill", value: "\(played.count) of \(games.count)")
                    tile("Top platform", icon: "square.stack.3d.up.fill", value: byPlatform.first?.name ?? "–")
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(Color.clear)

            if !mostPlayed.isEmpty {
                Section("Most played") {
                    let top = max(mostPlayed.first?.playSeconds ?? 1, 1)
                    ForEach(mostPlayed.prefix(10)) { game in
                        HStack(spacing: 12) {
                            CoverTile(game: game, isSelected: false, cornerRadius: 6)
                                .frame(width: 34, height: 45)
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(game.name).font(.body.weight(.semibold)).lineLimit(1)
                                    Spacer()
                                    Text(game.playTimeText).font(.subheadline.weight(.semibold)).monospacedDigit()
                                }
                                ProgressView(value: game.playSeconds, total: top)
                                    .tint(GamePalette.buttonColor(for: game))
                                Text("\(game.playCount) \(game.playCount == 1 ? "launch" : "launches")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            if !recent.isEmpty {
                Section("Recently played") {
                    ForEach(recent.prefix(6)) { game in
                        LabeledContent(game.name,
                                       value: game.lastPlayed?.formatted(.relative(presentation: .named)) ?? "")
                    }
                }
            }

            if !byPlatform.isEmpty {
                Section("By platform") {
                    ForEach(byPlatform, id: \.name) { item in
                        HStack {
                            PlatformBadge(platform: item.name == "No platform" ? "" : item.name)
                            Text(item.name)
                            Spacer()
                            Text("\(Game.durationText(item.seconds)) · \(item.launches)×")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
            }

            Section {
            } footer: {
                Text("Play time counts from when a game opens until you come back to IG Arcade, so time spent in other apps in between is counted too. Sessions over 8 hours are capped. Games played before version 1.20 only have launches.")
            }
        }
    }

    private func tile(_ title: String, icon: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
