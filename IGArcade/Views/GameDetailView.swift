import SwiftUI
import SwiftData

/// Full-screen page for one game: preview, artwork, info, stats and screenshots.
struct GameDetailView: View {
    @Environment(\.uiScale) private var ui
    let game: Game
    let actions: GameActions

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var controller: ControllerManager

    /// The banner shows the background image until you tap Trailer.
    @State private var playingTrailer = false
    @AppStorage(AppSettings.autoMedia) private var autoMedia = true
    @AppStorage(AppSettings.animationIntensity) private var intensityRaw = AnimationIntensity.full.rawValue

    @State private var showEditor = false
    @State private var editArtwork = false
    @State private var deleted = false
    @State private var expanded = false
    @State private var isRefreshing = false
    @State private var viewer: GalleryIndex?
    @State private var showFullscreen = false
    @AppStorage(AppSettings.detailLayout) private var layoutRaw = DetailLayout.hero.rawValue
    @State private var detailTab: DetailTab = .overview

    private var layout: DetailLayout { DetailLayout(rawValue: layoutRaw) ?? .hero }

    private enum DetailTab: String, CaseIterable, Identifiable {
        case overview = "Overview", trailer = "Trailer", screenshots = "Screenshots", stats = "Stats"
        var id: String { rawValue }
    }

    struct GalleryIndex: Identifiable {
        let id: Int
    }

    var body: some View {
        if deleted {
            Theme.backgroundBottom.ignoresSafeArea()
        } else {
            content
        }
    }

    private var content: some View {
        GeometryReader { geo in
            let compact = sizeClass == .compact || geo.size.width < 600
            switch layout {
            case .hero: heroLayout(geo: geo, compact: compact)
            case .theatre: theatreLayout(geo: geo, compact: compact)
            case .tabs: tabsLayout(geo: geo, compact: compact)
            case .panel: panelLayout(geo: geo, compact: compact)
            }
        }
        .background(Theme.backgroundBottom.ignoresSafeArea())
        .tint(GamePalette.buttonColor(for: game))
        .environment(\.artworkTint, GamePalette.buttonColor(for: game))
        .overlay(alignment: .topLeading) {
            CloseButton { dismiss() }
                .padding(.leading, 20)
                .padding(.top, 12)
        }
        .sheet(isPresented: $showEditor) {
            GameEditorView(game: game, startOnArtwork: editArtwork) {
                deleted = true
                dismiss()
            }
        }
        .fullScreenCover(item: $viewer) { index in
            ScreenshotViewer(urls: game.screenshotURLs, start: index.id)
        }
        .fullScreenCover(isPresented: $showFullscreen) {
            FullscreenVideoView(game: game, onPlayGame: actions.launch, keepPlayingOnClose: true)
                .environmentObject(controller)
        }
        .onChange(of: playingTrailer) { _, playing in
            if !playing { PreviewPlayer.shared.stop() }
        }
        // When the trailer finishes, go back to the banner.
        .onReceive(PreviewPlayer.shared.$finishedGameID) { finished in
            guard finished == game.uuid, playingTrailer else { return }
            withAnimation(.easeInOut(duration: 0.5)) { playingTrailer = false }
        }
        // Tabs layout: the Trailer tab plays the trailer, leaving it stops it.
        .onChange(of: detailTab) { _, tab in
            withAnimation(.easeInOut(duration: 0.3)) { playingTrailer = tab == .trailer && game.hasTrailer }
        }
        .task {
            guard autoMedia else { return }
            isRefreshing = true
            await MediaFetcher.refresh(game)
            isRefreshing = false
        }
        .onReceive(controller.events) { handle($0) }
        .tint(GamePalette.colors(for: game).first ?? Theme.accent)
        .environment(\.artworkTint, GamePalette.buttonColor(for: game))
    }

    // MARK: - A: Cinematic hero (scrolls)

    private func heroLayout(geo: GeometryProxy, compact: Bool) -> some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    hero(height: max(380, min(geo.size.height * 0.62, 640 * ui)), compact: compact)
                    VStack(alignment: .leading, spacing: 32) {
                        stats
                        if !game.screenshotURLs.isEmpty { gallery(compact: compact) }
                        about
                        infoCard
                    }
                    .padding(.horizontal, compact ? 16 : 32)
                }
                .padding(.bottom, 48)
            }
            .ignoresSafeArea(edges: .top)
    }

    // MARK: - Shared pieces

    /// One row where it fits; tighter, then on two rows, on a narrow screen. A row that's too wide
    /// would squeeze the text buttons into tall ovals and push the page past the screen edge.
    private func actionButtons(includeTrailer: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                playButton(padding: 20)
                favouriteButton
                if includeTrailer { trailerToggle() }
                editButtons
            }
            HStack(spacing: 8) {
                playButton(padding: 12)
                favouriteButton
                if includeTrailer { trailerToggle(padding: 10) }
                editButtons
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    playButton(padding: 20)
                    if includeTrailer { trailerToggle() }
                }
                HStack(spacing: 10) {
                    favouriteButton
                    editButtons
                }
            }
        }
    }

    private func playButton(padding: CGFloat) -> some View {
        Button {
            actions.launch(game)
        } label: {
            Label("Play", systemImage: "play.fill")
                .font(.headline)
                .lineLimit(1)
                .padding(.horizontal, padding)
                .padding(.vertical, 6)
        }
        .buttonStyle(.glassProminent)
        .tint(GamePalette.buttonColor(for: game))
    }

    private var favouriteButton: some View {
        GlassIconButton(symbol: game.isFavorite ? "heart.fill" : "heart",
                        label: game.isFavorite ? "Remove from Favourites" : "Add to Favourites") {
            actions.toggleFavorite(game)
        }
        .foregroundStyle(game.isFavorite ? Color.pink : Color.primary)
    }

    /// Change artwork and Edit, spaced by the row they're in.
    @ViewBuilder
    private var editButtons: some View {
        GlassIconButton(symbol: "photo.on.rectangle", label: "Change artwork") {
            editArtwork = true
            showEditor = true
        }
        GlassIconButton(symbol: "pencil", label: "Edit") {
            editArtwork = false
            showEditor = true
        }
    }

    /// Trailer / Banner switch, plus full screen while the trailer plays.
    @ViewBuilder
    private func trailerToggle(padding: CGFloat = 16) -> some View {
        if game.hasTrailer {
            Button {
                withAnimation(.easeInOut(duration: 0.35)) { playingTrailer.toggle() }
            } label: {
                Label(playingTrailer ? "Banner" : "Trailer",
                      systemImage: playingTrailer ? "photo.fill" : "play.rectangle.fill")
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, padding)
                    .padding(.vertical, 10)
            }
            .buttonStyle(FrostedButtonStyle())
            if playingTrailer {
                GlassIconButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Watch full screen") {
                    showFullscreen = true
                }
                .transition(.scale.combined(with: .opacity))
            }
        }
    }

    /// Background image, or the trailer while it plays (once, then back to the image).
    private var stage: some View {
        ZStack {
            ArcadeBackground(game: game, style: .screenshot,
                             previews: playingTrailer,
                             effects: false,
                             intensity: AnimationIntensity.effective(intensityRaw, reduceMotion: reduceMotion),
                             loopVideo: false)
            if playingTrailer, let youTube = game.youTubeID, game.videoURL == nil {
                YouTubePlayerView(videoID: youTube)
                    .transition(.opacity)
            }
        }
    }

    /// Big round play/stop button in the middle of a trailer frame.
    @ViewBuilder
    private var stageButton: some View {
        if game.hasTrailer {
            Button {
                withAnimation(.easeInOut(duration: 0.35)) { playingTrailer.toggle() }
            } label: {
                Image(systemName: playingTrailer ? "stop.fill" : "play.fill")
                    .font(.system(size: 30 * ui, weight: .bold))
                    .frame(width: 76 * ui, height: 76 * ui)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .opacity(playingTrailer ? 0.55 : 1)
            .accessibilityLabel(playingTrailer ? "Stop trailer" : "Play trailer")
        }
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 32) {
            stats
            if !game.screenshotURLs.isEmpty { gallery(compact: false) }
            about
            infoCard
        }
    }

    // MARK: - B: Trailer theatre

    private func theatreLayout(geo: GeometryProxy, compact: Bool) -> some View {
        let pad: CGFloat = compact ? 16 : 32
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ZStack {
                    stage
                    stageButton
                }
                .overlay(alignment: .bottomTrailing) {
                    if playingTrailer {
                        GlassIconButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Watch full screen") {
                            showFullscreen = true
                        }
                        .padding(14)
                    }
                }
                .frame(height: max(260, geo.size.height * 0.55))
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.12)) }
                .padding(.horizontal, pad)
                .padding(.top, 64)

                HStack(alignment: .top, spacing: 20) {
                    CoverTile(game: game, isSelected: false, cornerRadius: 16)
                        .frame(width: (compact ? 84 : 130) * ui, height: (compact ? 112 : 173) * ui)
                    VStack(alignment: .leading, spacing: 8) {
                        badges
                        Text(game.name)
                            .font(.system(size: (compact ? 26 : 36) * ui, weight: .bold, design: .rounded))
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                        if !metaLine.isEmpty {
                            Text(metaLine).font(.headline).foregroundStyle(.secondary)
                        }
                        if game.rating > 0 { ratingView }
                        if !game.appDescription.isEmpty {
                            Text(game.appDescription)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                        actionButtons(includeTrailer: false)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, pad)

                sections
                    .padding(.horizontal, pad)
            }
            .padding(.bottom, 48)
        }
    }

    // MARK: - C: Tabs

    private func tabsLayout(geo: GeometryProxy, compact: Bool) -> some View {
        let pad: CGFloat = compact ? 16 : 32
        return VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                ArcadeBackground(game: game, style: .screenshot, previews: false, effects: false,
                                 intensity: AnimationIntensity.effective(intensityRaw, reduceMotion: reduceMotion))
                LinearGradient(colors: [.clear, Theme.backgroundBottom], startPoint: .center, endPoint: .bottom)
                    .allowsHitTesting(false)
                HStack(alignment: .bottom, spacing: 18) {
                    CoverTile(game: game, isSelected: false, cornerRadius: 14)
                        .frame(width: (compact ? 76 : 110) * ui, height: (compact ? 101 : 147) * ui)
                    VStack(alignment: .leading, spacing: 6) {
                        badges
                        Text(game.name)
                            .font(.system(size: (compact ? 26 : 38) * ui, weight: .bold, design: .rounded))
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                        if !metaLine.isEmpty {
                            Text(metaLine).font(.headline).foregroundStyle(.secondary)
                        }
                        actionButtons(includeTrailer: false)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, pad)
                .padding(.bottom, 12)
            }
            .frame(height: max(240, geo.size.height * 0.36))
            .clipped()
            .ignoresSafeArea(edges: .top)

            Picker("Section", selection: $detailTab) {
                ForEach(DetailTab.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, pad)

            ScrollView {
                Group {
                    switch detailTab {
                    case .overview:
                        VStack(alignment: .leading, spacing: 28) {
                            about
                            infoCard
                        }
                    case .trailer:
                        trailerPane(height: max(240, geo.size.height * 0.45))
                    case .screenshots:
                        screenshotGrid
                    case .stats:
                        VStack(alignment: .leading, spacing: 20) {
                            stats
                            if game.rating > 0 { ratingView }
                        }
                    }
                }
                .padding(.horizontal, pad)
                .padding(.vertical, 8)
            }
        }
    }

    @ViewBuilder
    private func trailerPane(height: CGFloat) -> some View {
        if game.hasTrailer {
            ZStack {
                stage
                stageButton
            }
            .overlay(alignment: .bottomTrailing) {
                GlassIconButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Watch full screen") {
                    playingTrailer = true
                    showFullscreen = true
                }
                .padding(14)
            }
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        } else {
            Text("No trailer yet. Add one in Edit → Trailer.")
                .foregroundStyle(.secondary)
                .padding(.vertical, 20)
        }
    }

    @ViewBuilder
    private var screenshotGrid: some View {
        if game.screenshotURLs.isEmpty {
            Text("No screenshots yet. Add them in Edit → Artwork.")
                .foregroundStyle(.secondary)
                .padding(.vertical, 20)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260 * ui), spacing: 14)], spacing: 14) {
                ForEach(Array(game.screenshotURLs.enumerated()), id: \.offset) { index, url in
                    RemoteImageView(url: url, height: 150 * ui, aspect: 16 / 9)
                        .frame(maxWidth: .infinity)
                        .onTapGesture { viewer = GalleryIndex(id: index) }
                }
            }
        }
    }

    // MARK: - D: Side panel

    private func panelLayout(geo: GeometryProxy, compact: Bool) -> some View {
        let panelWidth = compact ? geo.size.width : min(max(geo.size.width * 0.4, 360), 560)
        return ZStack(alignment: .bottomLeading) {
            stage
                .ignoresSafeArea()
            if !compact {
                HStack(spacing: 10) {
                    trailerToggle()
                }
                .padding(.leading, 28)
                .padding(.bottom, 28)
            }
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(alignment: .bottom, spacing: 14) {
                            CoverTile(game: game, isSelected: false, cornerRadius: 12)
                                .frame(width: 96 * ui, height: 128 * ui)
                            VStack(alignment: .leading, spacing: 6) {
                                badges
                                Text(game.name)
                                    .font(.system(size: 28 * ui, weight: .bold, design: .rounded))
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.6)
                                if !metaLine.isEmpty {
                                    Text(metaLine).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                        actionButtons(includeTrailer: compact)
                        if game.rating > 0 { ratingView }
                        about
                        stats
                        if !game.screenshotURLs.isEmpty { gallery(compact: true) }
                        infoCard
                    }
                    .padding(24)
                    .padding(.top, compact ? 40 : 56)
                }
                .frame(width: panelWidth)
                .background(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
            }
            .ignoresSafeArea(edges: .vertical)
        }
    }

    // MARK: - Hero

    private func hero(height: CGFloat, compact: Bool) -> some View {
        let intensity = AnimationIntensity.effective(intensityRaw, reduceMotion: reduceMotion)

        return ZStack(alignment: .bottomLeading) {
            ArcadeBackground(game: game, style: .screenshot,
                             previews: playingTrailer,
                             effects: false, intensity: intensity,
                             loopVideo: false)
            LinearGradient(colors: [.clear, Theme.backgroundBottom], startPoint: .center, endPoint: .bottom)
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom, spacing: compact ? 16 : 28) {
                    CoverTile(game: game, isSelected: false, cornerRadius: compact ? 16 : 24)
                        .frame(width: (compact ? 110 : 190) * ui, height: (compact ? 147 : 253) * ui)

                    VStack(alignment: .leading, spacing: 10) {
                        badges
                        Text(game.name)
                            .font(.system(size: (compact ? 30 : 46) * ui, weight: .bold, design: .rounded))
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                        if !metaLine.isEmpty {
                            Text(metaLine)
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                        if game.rating > 0 { ratingView }
                        if !compact {
                            actionButtons(includeTrailer: true)
                                .padding(.top, 4)
                        }
                    }
                }
                // Narrow screen: the buttons get the full width below the cover.
                if compact { actionButtons(includeTrailer: true) }
            }
            .padding(.horizontal, compact ? 16 : 32)
            .padding(.bottom, 20)
        }
        .frame(height: height)
        .clipped()
    }

    @ViewBuilder
    private var badges: some View {
        if game.isFavorite || isRefreshing {
            HStack(spacing: 8) {
                if game.isFavorite {
                    Label("Favourite", systemImage: "heart.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.pink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassEffect(.regular, in: .capsule)
                }
                if isRefreshing {
                    ProgressView().controlSize(.small)
                }
            }
        }
    }

    private var metaLine: String {
        [game.platform, game.releaseDate.map { $0.formatted(.dateTime.year()) } ?? "", game.genre, game.ageRating].map(\.trimmed).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var ratingView: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(0..<5, id: \.self) { index in
                    let value = game.rating - Double(index)
                    Image(systemName: value >= 0.75 ? "star.fill" : (value >= 0.25 ? "star.leadinghalf.filled" : "star"))
                }
            }
            .foregroundStyle(.yellow)
            Text(String(format: "%.1f", game.rating)).fontWeight(.semibold)
            if game.ratingCount > 0 {
                Text("· \(game.ratingCount.formatted(.number.notation(.compactName))) ratings")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
    }

    // MARK: - Sections

    private struct Stat: Identifiable {
        let title: String
        let icon: String
        let value: String
        let detail: String
        var id: String { title }
    }

    private var statItems: [Stat] {
        // Platform is already in the badge and subtitle.
        // Every card has a value and a subtitle, so they are all the same height.
        let launched = game.playCount == 1 ? "Launched once" : "Launched \(game.playCount)×"
        var items: [Stat] = []
        if let last = game.lastPlayed {
            items.append(Stat(title: "Last played", icon: "clock", value: last.relativeText,
                              detail: game.playSeconds >= 60 ? last.formatted(.dateTime.day().month()) : launched))
            // Play time only once there is something measured.
            if game.playSeconds >= 60 {
                items.append(Stat(title: "Play time", icon: "hourglass", value: game.playTimeText, detail: launched))
            }
        } else {
            items.append(Stat(title: "Played", icon: "play.circle", value: "Not yet", detail: "Tap Play to start"))
        }
        items.append(Stat(title: "Released", icon: "calendar.badge.clock",
                          value: game.releaseDate?.relativeText ?? "Unknown",
                          detail: game.releaseDate.map { $0.formatted(.dateTime.year()) } ?? "Add it in Edit"))
        items.append(Stat(title: "Added", icon: "calendar", value: game.createdAt.relativeText,
                          detail: game.createdAt.formatted(.dateTime.day().month())))
        return items
    }

    /// One row of equal cards; two rows when they don't fit. Each row fills the width, so there is never a gap.
    private var stats: some View {
        let items = statItems
        return ViewThatFits(in: .horizontal) {
            statRow(items)
            VStack(spacing: 14) {
                statRow(Array(items.prefix(2)))
                statRow(Array(items.dropFirst(2)))
            }
        }
    }

    private func statRow(_ items: [Stat]) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(items) { item in
                statTile(item.title, icon: item.icon, value: item.value, detail: item.detail)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func statTile(_ title: String, icon: String, value: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.title3.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail ?? " ")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }

    private func gallery(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Screenshots").font(.title2.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(Array(game.screenshotURLs.enumerated()), id: \.offset) { index, url in
                        RemoteImageView(url: url, height: compact ? 160 : 230, aspect: 16 / 9)
                            .onTapGesture { viewer = GalleryIndex(id: index) }
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    @ViewBuilder
    private var about: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("About").font(.title2.bold())
            if !game.appDescription.isEmpty {
                Text(game.appDescription)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(expanded ? nil : 4)
                HStack(spacing: 16) {
                    Button(expanded ? "Show less" : "Read more") {
                        withAnimation(.snappy) { expanded.toggle() }
                    }
                    .font(.subheadline.weight(.semibold))
                    Spacer()
                    if !game.wikidataID.isEmpty,
                       let link = URL(string: "https://www.wikidata.org/wiki/Special:GoToLinkedPage/enwiki/\(game.wikidataID)") {
                        Link(destination: link) {
                            Label("Source: Wikipedia · CC BY-SA", systemImage: "w.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Text("No description yet. Tap Edit to write one and add screenshots.")
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button {
                        showEditor = true
                    } label: {
                        Label("Add description", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(.glass)
                }
            }
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            infoRow("Developer", game.developer)
            infoRow("Publisher", game.publisher)
            infoRow("Released", game.releaseDate.map { "\($0.formatted(.dateTime.year())) · \($0.relativeText)" } ?? "")
            infoRow("Genre", game.genre)
            infoRow("Platform", game.platform)
            infoRow("Age rating", game.ageRating)
            infoRow("Opens with", game.launchMethodSummary)
            infoRow("Preview video", videoSource, last: true)
        }
        .padding(.horizontal, 18)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private var videoSource: String {
        if MediaStore.videoFileURL(named: game.localVideoName) != nil { return "Your video" }
        let link = game.previewVideoURL
        if link.hasPrefix("youtube:") { return "YouTube" }
        if link.contains("steamstatic") || link.contains("steampowered") { return "Steam" }
        if link.contains("playstation.net") { return "PlayStation Store" }
        if link.contains("archive.org") { return "Internet Archive" }
        if link.contains("apple.com") || link.contains("mzstatic") { return "App Store" }
        if !link.isEmpty { return "Xbox Store" }
        return "None"
    }

    @ViewBuilder
    private func infoRow(_ title: String, _ value: String, last: Bool = false) -> some View {
        let shown = value.trimmed.isEmpty ? "Unknown" : value
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(shown).fontWeight(.semibold).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 13)
        if !last { Divider() }
    }

    // MARK: - Controller

    private func handle(_ input: ControllerInput) {
        if showEditor {
            if input == .b { showEditor = false }
            return
        }
        if viewer != nil {
            if input == .b { viewer = nil }
            return
        }
        if showFullscreen { return }
        switch input {
        case .a: actions.launch(game)
        case .b: dismiss()
        case .y: showEditor = true
        case .x: actions.toggleFavorite(game)
        case .rightShoulder, .leftShoulder:
            if layout == .tabs {
                let all = DetailTab.allCases
                let index = all.firstIndex(of: detailTab) ?? 0
                let step = input == .rightShoulder ? 1 : -1
                detailTab = all[(index + step + all.count) % all.count]
            } else if game.hasTrailer {
                withAnimation(.easeInOut(duration: 0.35)) { playingTrailer.toggle() }
            }
        default: break
        }
    }
}

/// Loads a remote screenshot through the disk cache; keeps its own aspect ratio.
struct RemoteImageView: View {
    let url: String
    let height: CGFloat
    /// Fixed width : height (e.g. 16/9) so a row of screenshots lines up; nil keeps each image's own shape.
    var aspect: CGFloat? = nil
    @State private var image: UIImage?

    var body: some View {
        if let aspect { fixedShape(aspect) } else { naturalShape }
    }

    /// Fixed shape: the picture fills a 16:9 frame and is cropped, so every screenshot lines up.
    private func fixedShape(_ aspect: CGFloat) -> some View {
        Rectangle()
            .fill(.white.opacity(0.06))
            .aspectRatio(aspect, contentMode: .fit)
            .frame(height: height)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ProgressView()
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
            .task(id: url) {
                image = await MediaStore.remoteImage(url, maxPixel: 1200)
            }
    }

    private var naturalShape: some View {
        let aspect = image.map { $0.size.width / max($0.size.height, 1) } ?? 16 / 9
        return ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(.white.opacity(0.06))
                ProgressView()
            }
        }
        .frame(width: height * aspect, height: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
        .task(id: url) {
            image = await MediaStore.remoteImage(url, maxPixel: 1200)
        }
    }
}

/// Full-screen, swipeable screenshot viewer.
struct ScreenshotViewer: View {
    let urls: [String]
    let start: Int
    @Environment(\.dismiss) private var dismiss
    @State private var selection = 0
    @State private var images: [Int: UIImage] = [:]

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            TabView(selection: $selection) {
                ForEach(Array(urls.enumerated()), id: \.offset) { index, url in
                    Group {
                        if let image = images[index] {
                            Image(uiImage: image).resizable().scaledToFit()
                        } else {
                            ProgressView()
                        }
                    }
                    .tag(index)
                    .task {
                        if images[index] == nil {
                            images[index] = await MediaStore.remoteImage(url, maxPixel: 2400)
                        }
                    }
                }
            }
            .tabViewStyle(.page)
            .ignoresSafeArea()

            CloseButton { dismiss() }
                .padding(20)
        }
        .onAppear { selection = start }
    }
}
