import SwiftUI
import SwiftData

/// Full-screen page for one game: preview, artwork, info, stats and screenshots.
struct GameDetailView: View {
    let game: Game
    let actions: GameActions

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.gameOfTheDayID) private var gameOfTheDayID
    @EnvironmentObject private var controller: ControllerManager

    /// The banner shows the background image until you tap Trailer.
    @State private var playingTrailer = false
    @AppStorage(AppSettings.autoMedia) private var autoMedia = true
    @AppStorage(AppSettings.animationIntensity) private var intensityRaw = AnimationIntensity.full.rawValue

    @State private var showEditor = false
    @State private var deleted = false
    @State private var expanded = false
    @State private var isRefreshing = false
    @State private var viewer: GalleryIndex?
    @State private var showFullscreen = false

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
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    hero(height: max(380, min(geo.size.height * 0.62, 640)), compact: compact)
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
        .background(Theme.backgroundBottom.ignoresSafeArea())
        .overlay(alignment: .topLeading) {
            GlassIconButton(symbol: "xmark", label: "Close") { dismiss() }
                .padding(.leading, 20)
                .padding(.top, 12)
        }
        .sheet(isPresented: $showEditor) {
            GameEditorView(game: game) {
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
        .task {
            guard autoMedia, !game.bundleID.trimmed.isEmpty else { return }
            isRefreshing = true
            await MediaFetcher.refresh(game)
            isRefreshing = false
        }
        .onReceive(controller.events) { handle($0) }
    }

    // MARK: - Hero

    private func hero(height: CGFloat, compact: Bool) -> some View {
        let intensity = AnimationIntensity.effective(intensityRaw, reduceMotion: reduceMotion)

        return ZStack(alignment: .bottomLeading) {
            ArcadeBackground(game: game, style: .screenshot,
                             previews: playingTrailer,
                             effects: false, intensity: intensity)
            LinearGradient(colors: [.clear, Theme.backgroundBottom], startPoint: .center, endPoint: .bottom)
                .allowsHitTesting(false)

            HStack(alignment: .bottom, spacing: compact ? 16 : 28) {
                CoverTile(game: game, isSelected: false, cornerRadius: compact ? 16 : 24)
                    .frame(width: compact ? 110 : 190, height: compact ? 147 : 253)

                VStack(alignment: .leading, spacing: 10) {
                    badges
                    Text(game.name)
                        .font(.system(size: compact ? 30 : 46, weight: .bold, design: .rounded))
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    if !metaLine.isEmpty {
                        Text(metaLine)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    if game.rating > 0 { ratingView }
                    HStack(spacing: 12) {
                        Button {
                            actions.launch(game)
                        } label: {
                            Label("Play", systemImage: "play.fill")
                                .font(.headline)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        GlassIconButton(symbol: game.isFavorite ? "heart.fill" : "heart",
                                        label: game.isFavorite ? "Remove from Favourites" : "Add to Favourites") {
                            actions.toggleFavorite(game)
                        }
                        .foregroundStyle(game.isFavorite ? Color.pink : Color.primary)
                        if game.videoURL != nil {
                            Button {
                                withAnimation(.easeInOut(duration: 0.35)) { playingTrailer.toggle() }
                            } label: {
                                Label(playingTrailer ? "Banner" : "Trailer",
                                      systemImage: playingTrailer ? "photo.fill" : "play.rectangle.fill")
                                    .font(.headline)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                            }
                            .buttonStyle(.glass)
                            if playingTrailer {
                                GlassIconButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Watch full screen") {
                                    showFullscreen = true
                                }
                                .transition(.scale.combined(with: .opacity))
                            }
                        }
                        GlassIconButton(symbol: "pencil", label: "Edit") { showEditor = true }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, compact ? 16 : 32)
            .padding(.bottom, 20)
        }
        .frame(height: height)
        .clipped()
    }

    @ViewBuilder
    private var badges: some View {
        let isToday = gameOfTheDayID == game.uuid
        if isToday || game.isFavorite || isRefreshing {
            HStack(spacing: 8) {
                if isToday {
                    Label("Game of the Day", systemImage: "sparkles")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.accentGradient, in: Capsule())
                }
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
        [game.platform, game.genre, game.ageRating].map(\.trimmed).filter { !$0.isEmpty }.joined(separator: " · ")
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

    private var stats: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
            statTile("Last played", icon: "clock",
                     value: game.lastPlayed?.formatted(date: .abbreviated, time: .shortened) ?? "Never")
            statTile("Launches", icon: "play.circle", value: "\(game.playCount)")
            statTile("Platform", icon: "gamecontroller", value: game.platform.trimmed.isEmpty ? "Not set" : game.platform)
            statTile("Added", icon: "calendar", value: game.createdAt.formatted(date: .abbreviated, time: .omitted))
        }
    }

    private func statTile(_ title: String, icon: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }

    private func gallery(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Screenshots").font(.title2.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(Array(game.screenshotURLs.enumerated()), id: \.offset) { index, url in
                        RemoteImageView(url: url, height: compact ? 160 : 230)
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
                    .lineLimit(expanded ? nil : 6)
                Button(expanded ? "Show less" : "Show more") {
                    withAnimation(.snappy) { expanded.toggle() }
                }
                .font(.subheadline.weight(.semibold))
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
                    if !game.bundleID.trimmed.isEmpty {
                        Button {
                            Task {
                                isRefreshing = true
                                await MediaFetcher.refresh(game, force: true)
                                isRefreshing = false
                            }
                        } label: {
                            Label("Look up on App Store", systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(.glass)
                        .disabled(isRefreshing)
                    }
                }
            }
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            infoRow("Developer", game.developer)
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
        if !game.previewVideoURL.isEmpty { return "App Store preview" }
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
            if game.videoURL != nil { withAnimation(.easeInOut(duration: 0.35)) { playingTrailer.toggle() } }
        default: break
        }
    }
}

/// Loads a remote screenshot through the disk cache; keeps its own aspect ratio.
struct RemoteImageView: View {
    let url: String
    let height: CGFloat
    @State private var image: UIImage?

    var body: some View {
        let aspect = image.map { $0.size.width / max($0.size.height, 1) } ?? 16 / 9
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(.white.opacity(0.06))
                ProgressView()
            }
        }
        .frame(width: height * aspect, height: height)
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

            GlassIconButton(symbol: "xmark", label: "Close") { dismiss() }
                .padding(20)
        }
        .onAppear { selection = start }
    }
}
