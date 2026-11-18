import SwiftUI
import SwiftData

/// Settings page: games that are probably in the library twice. Pick the one to keep;
/// what the others have extra (artwork, info, folders, play stats) is merged into it.
struct DuplicatesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: Game.librarySort) private var games: [Game]

    struct MergePlan: Identifiable {
        let keep: Game
        let others: [Game]
        var id: UUID { keep.uuid }
    }

    @State private var plan: MergePlan?
    @State private var message: String?

    /// "The Legend of Zelda: Ocarina of Time" and "legend of zelda ocarina of time" give the same key.
    static func nameKey(_ name: String) -> String {
        var text = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "&", with: " and ")
        text = text.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
        if text.hasPrefix("the ") { text.removeFirst(4) }
        return text.replacingOccurrences(of: " ", with: "")
    }

    /// Same name (and same platform, or one has none), or the same app ID.
    static func groups(in games: [Game]) -> [[Game]] {
        var parent = Array(games.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        func join(_ a: Int, _ b: Int) { parent[root(a)] = root(b) }

        var byName: [String: [Int]] = [:]
        var byBundle: [String: Int] = [:]
        for (index, game) in games.enumerated() {
            let key = nameKey(game.name)
            if !key.isEmpty { byName[key, default: []].append(index) }
            let bundle = game.bundleID.trimmed.lowercased()
            if !bundle.isEmpty {
                if let other = byBundle[bundle] { join(index, other) } else { byBundle[bundle] = index }
            }
        }
        for indices in byName.values where indices.count > 1 {
            for (n, a) in indices.enumerated() {
                for b in indices[(n + 1)...] {
                    let pa = Platforms.key(Platforms.group(games[a].platform))
                    let pb = Platforms.key(Platforms.group(games[b].platform))
                    if pa.isEmpty || pb.isEmpty || pa == pb { join(a, b) }
                }
            }
        }
        var buckets: [Int: [Game]] = [:]
        for index in games.indices { buckets[root(index), default: []].append(games[index]) }
        return buckets.values.filter { $0.count > 1 }.sorted { $0[0].name < $1[0].name }
    }

    var body: some View {
        let groups = Self.groups(in: games)
        List {
            if groups.isEmpty {
                ContentUnavailableView("No duplicates", systemImage: "checkmark.seal.fill",
                                       description: Text("Every game in your library is only in it once."))
            } else {
                Section {
                } footer: {
                    Text("Tap Keep on the one you want to keep. Its empty fields are filled from the others, folders and play stats are combined, then the others are deleted.")
                }
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(groups, id: \.first!.uuid) { group in
                Section("\(group.count) × \(group[0].name)") {
                    ForEach(group) { game in
                        row(game, group: group)
                    }
                }
            }
        }
        .navigationTitle("Duplicates")
        .confirmationDialog(plan.map { "Keep \($0.keep.name) and merge \($0.others.count) other\($0.others.count == 1 ? "" : "s")?" } ?? "",
                            isPresented: Binding(get: { plan != nil }, set: { if !$0 { plan = nil } }),
                            titleVisibility: .visible) {
            Button("Merge and delete the others", role: .destructive) {
                if let plan { merge(plan) }
            }
        } message: {
            Text("This can't be undone.")
        }
    }

    private func row(_ game: Game, group: [Game]) -> some View {
        HStack(spacing: 12) {
            CoverTile(game: game, isSelected: false, cornerRadius: 6)
                .frame(width: 40, height: 53)
            VStack(alignment: .leading, spacing: 4) {
                Text(game.name).font(.body.weight(.semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    if !game.platform.trimmed.isEmpty { PlatformBadge(platform: game.platform) }
                    Text("Added \(game.createdAt.formatted(date: .abbreviated, time: .omitted))")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Text(contents(of: game)).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Button("Keep") {
                plan = MergePlan(keep: game, others: group.filter { $0.uuid != game.uuid })
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 2)
    }

    private func contents(of game: Game) -> String {
        var parts: [String] = []
        if game.coverData != nil { parts.append("cover") }
        if game.backdropData != nil { parts.append("background") }
        if game.videoURL != nil { parts.append("video") }
        if !game.appDescription.trimmed.isEmpty { parts.append("info") }
        if game.hasLaunchMethod { parts.append(game.launchMethodSummary) }
        parts.append("\(game.playCount) launches")
        return parts.joined(separator: " · ")
    }

    private func merge(_ plan: MergePlan) {
        let keep = plan.keep
        var coverChanged = false
        func fill(_ value: inout String, _ other: String) {
            if value.trimmed.isEmpty, !other.trimmed.isEmpty { value = other }
        }
        for other in plan.others {
            if keep.coverData == nil, let data = other.coverData { keep.coverData = data; coverChanged = true }
            if keep.backdropData == nil { keep.backdropData = other.backdropData }
            if keep.localVideoName.isEmpty, !other.localVideoName.isEmpty {
                keep.localVideoName = other.localVideoName
                other.localVideoName = ""
            }
            fill(&keep.previewVideoURL, other.previewVideoURL)
            if keep.screenshotURLs.isEmpty { keep.screenshotURLs = other.screenshotURLs }
            fill(&keep.bundleID, other.bundleID)
            fill(&keep.urlScheme, other.urlScheme)
            fill(&keep.shortcutName, other.shortcutName)
            fill(&keep.platform, other.platform)
            fill(&keep.genre, other.genre)
            fill(&keep.developer, other.developer)
            fill(&keep.publisher, other.publisher)
            fill(&keep.appDescription, other.appDescription)
            fill(&keep.ageRating, other.ageRating)
            fill(&keep.wikidataID, other.wikidataID)
            if keep.releaseDate == nil { keep.releaseDate = other.releaseDate }
            if keep.appStoreID == 0 { keep.appStoreID = other.appStoreID }
            keep.folderIDs = Array(Set(keep.folderIDs).union(other.folderIDs))
            keep.playCount += other.playCount
            keep.playSeconds += other.playSeconds
            if let last = other.lastPlayed, last > (keep.lastPlayed ?? .distantPast) { keep.lastPlayed = last }
            keep.isFavorite = keep.isFavorite || other.isFavorite
            if other.createdAt < keep.createdAt { keep.createdAt = other.createdAt }
            context.delete(other)
        }
        if coverChanged { GamePalette.invalidate(keep) }
        try? context.save()
        message = "Merged into \(keep.name)."
        self.plan = nil
    }
}
