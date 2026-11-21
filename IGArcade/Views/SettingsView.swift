import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// The pages in the Settings sidebar.
enum SettingsPage: String, CaseIterable, Identifiable, Hashable {
    case appearance, soundMotion, library, launching, controller, gameInfo, storage, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "Appearance"
        case .soundMotion: return "Sound & motion"
        case .library: return "Library"
        case .launching: return "Launching"
        case .controller: return "Controller"
        case .gameInfo: return "Game info"
        case .storage: return "Storage & backup"
        case .about: return "About"
        }
    }

    var icon: String {
        switch self {
        case .appearance: return "rectangle.on.rectangle"
        case .soundMotion: return "speaker.wave.2.fill"
        case .library: return "square.grid.2x2.fill"
        case .launching: return "arrow.right.circle.fill"
        case .controller: return "gamecontroller.fill"
        case .gameInfo: return "text.magnifyingglass"
        case .storage: return "externaldrive.fill"
        case .about: return "info.circle.fill"
        }
    }

    /// Sidebar groups; the last group has no title.
    static let groups: [(title: String?, pages: [SettingsPage])] = [
        ("Look & feel", [.appearance, .soundMotion]),
        ("Games", [.library, .launching, .controller, .gameInfo]),
        ("Data", [.storage]),
        (nil, [.about]),
    ]
}

/// Settings in the iPad style: grouped categories in a sidebar, the chosen page on the right.
/// In a narrow window it becomes a normal list that opens each page.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var controller: ControllerManager

    @Query(sort: Game.librarySort) private var games: [Game]
    @Query(sort: [SortDescriptor(\GameFolder.sortOrder), SortDescriptor(\GameFolder.createdAt)]) private var folders: [GameFolder]
    @Query private var logos: [PlatformLogo]

    @AppStorage(AppSettings.layoutMode) private var layoutRaw = LayoutMode.carousel.rawValue
    @AppStorage(AppSettings.backgroundStyle) private var backgroundRaw = BackgroundStyle.screenshot.rawValue
    @AppStorage(AppSettings.videoPosition) private var videoPositionRaw = VideoPosition.background.rawValue
    @AppStorage(AppSettings.platformBadges) private var platformBadges = true
    @AppStorage(AppSettings.autoPreviews) private var autoPreviews = false
    @AppStorage(AppSettings.previewSound) private var previewSound = true
    @AppStorage(AppSettings.trailerIgnoresSilent) private var trailerIgnoresSilent = true
    @AppStorage(AppSettings.navigationSounds) private var navigationSounds = true
    @AppStorage(AppSettings.uiVolume) private var uiVolume = 1.0
    @AppStorage(AppSettings.startupSound) private var startupSound = true
    @AppStorage(AppSettings.ambientSounds) private var ambientSounds = false
    @AppStorage(AppSettings.ambientEffects) private var ambientEffects = true
    @AppStorage(AppSettings.animationIntensity) private var intensityRaw = AnimationIntensity.full.rawValue
    @AppStorage(AppSettings.bootAnimation) private var bootAnimation = true
    @AppStorage(AppSettings.tapOpensDetails) private var tapOpensDetails = true
    @AppStorage(AppSettings.autoMedia) private var autoMedia = true
    @AppStorage(AppSettings.directLaunch) private var directLaunch = true
    @AppStorage(AppSettings.showControllerHints) private var showHints = true
    @AppStorage(AppSettings.detailLayout) private var detailLayoutRaw = DetailLayout.hero.rawValue
    @AppStorage(AppSettings.navSoundStyle) private var navSoundRaw = NavSound.thock.rawValue
    @AppStorage(AppSettings.launchSoundStyle) private var launchSoundRaw = LaunchSound.whoosh.rawValue
    @AppStorage(AppSettings.startupSoundStyle) private var startupSoundRaw = StartupSound.chime.rawValue
    @AppStorage(AppSettings.ambientToneStyle) private var toneRaw = AmbientTone.warmPad.rawValue
    @AppStorage(AppSettings.effectStyle) private var effectStyleRaw = EffectStyle.particles.rawValue
    @AppStorage(AppSettings.previewVolume) private var previewVolume = 1.0
    @AppStorage(AppSettings.sourceWikipedia) private var sourceWikipedia = true
    @AppStorage(AppSettings.sourceSteam) private var sourceSteam = true
    @AppStorage(AppSettings.sourceRetro) private var sourceRetro = true
    @AppStorage(AppSettings.sourceAppStore) private var sourceAppStore = false
    @AppStorage(AppSettings.sourceNintendo) private var sourceNintendo = true
    @AppStorage(AppSettings.sourceXbox) private var sourceXbox = true
    @AppStorage(AppSettings.sourcePlayStation) private var sourcePlayStation = true
    @AppStorage(AppSettings.sourceArchive) private var sourceArchive = true
    @AppStorage(AppSettings.sourceYouTube) private var sourceYouTube = true
    @AppStorage(AppSettings.themeSongs) private var themeSongs = false
    @AppStorage(AppSettings.themeVolume) private var themeVolume = 0.6
    @AppStorage(AppSettings.themeSearch) private var themeSearch = true
    @AppStorage(AppSettings.effectCoverColors) private var effectCoverColors = true
    @AppStorage(AppSettings.statusBar) private var statusBar = true
    @AppStorage(AppSettings.continueRow) private var continueRow = false

    @State private var page: SettingsPage? = .appearance
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    @State private var exportDocument: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingImport: BackupFile?
    @State private var message: String?
    @State private var cacheSize: Int64 = 0
    @State private var videosSize: Int64 = 0
    @State private var screenshotsSize: Int64 = 0
    @State private var librarySize: Int64 = 0
    @State private var totalSize: Int64 = 0
    @State private var spaceItems: [MediaStore.SpaceItem]?
    @State private var isScanningSpace = false
    @State private var pendingDelete: MediaStore.SpaceItem?
    @State private var foreignBytes: Int64 = 0
    @State private var confirmDeleteForeign = false
    @State private var isDeleting = false
    @State private var confirmClearCache = false
    @State private var refreshProgress: (done: Int, total: Int)?
    @State private var isCheckingUpdate = false
    @State private var update: UpdateChecker.Outcome?

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private var appVersion: String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? version : "\(version) (\(build))"
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: $page) {
                ForEach(SettingsPage.groups.indices, id: \.self) { index in
                    let group = SettingsPage.groups[index]
                    Section {
                        ForEach(group.pages) { item in sidebarRow(item) }
                    } header: {
                        if let title = group.title { Text(title) }
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        } detail: {
            NavigationStack {
                content(for: page ?? .appearance)
                    .navigationTitle((page ?? .appearance).title)
                    .navigationBarTitleDisplayMode(.large)
            }
        }
        .navigationSplitViewStyle(.balanced)
        .fileExporter(isPresented: $showExporter, document: exportDocument, contentType: .json,
                      defaultFilename: BackupService.defaultFilename) { result in
            switch result {
            case .success: message = "Backup saved."
            case .failure(let error): message = "Couldn't save the backup. \(error.localizedDescription)"
            }
        }
        .background {
            // Separate host view so the importer never collides with the exporter.
            Color.clear
                .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                    switch result {
                    case .success(let url):
                        let accessing = url.startAccessingSecurityScopedResource()
                        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                        do {
                            pendingImport = try BackupService.decode(Data(contentsOf: url))
                        } catch {
                            message = "That file isn't an IG Arcade backup."
                        }
                    case .failure(let error):
                        message = "Couldn't open the file. \(error.localizedDescription)"
                    }
                }
        }
        .confirmationDialog("Import \((pendingImport?.games.count ?? 0).counted("game"))?",
                            isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
                            titleVisibility: .visible) {
            Button("Add to my library") { restore(replace: false) }
            Button("Replace my library", role: .destructive) { restore(replace: true) }
            Button("Cancel", role: .cancel) { pendingImport = nil }
        } message: {
            Text("Add keeps your current games and updates matching ones. Replace deletes your current games first.")
        }
        .confirmationDialog("Clear cached images?", isPresented: $confirmClearCache, titleVisibility: .visible) {
            Button("Clear cache", role: .destructive) {
                MediaStore.clearCache()
                Task { await measureStorage() }
            }
        } message: {
            Text("Removes downloaded screenshots and gallery images. They download again when needed. Your games, their artwork and your own videos and screenshots are kept.")
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .task { await measureStorage() }
    }

    private func sidebarRow(_ item: SettingsPage) -> some View {
        NavigationLink(value: item) {
            HStack(spacing: 12) {
                Image(systemName: item.icon)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(page == item ? Color.white : Color.primary)
                    .frame(width: 32, height: 32)
                    .background(page == item ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.1)),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(item.title)
                    .font(.body.weight(.medium))
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Pages

    @ViewBuilder
    private func content(for page: SettingsPage) -> some View {
        switch page {
        case .appearance: appearancePage
        case .soundMotion: soundPage
        case .library: libraryPage
        case .launching: launchingPage
        case .controller: controllerPage
        case .gameInfo: gameInfoPage
        case .storage: storagePage
        case .about: aboutPage
        }
    }

    // MARK: Appearance

    private var appearancePage: some View {
        Form {
            Section("Home screen layout") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
                    ForEach(LayoutMode.allCases) { mode in
                        LayoutThumbnail(mode: mode, selected: layoutRaw == mode.rawValue) {
                            layoutRaw = mode.rawValue
                        }
                    }
                }
                .padding(.vertical, 6)
                Text((LayoutMode(rawValue: layoutRaw) ?? .carousel).subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Look") {
                segmented("Background style",
                          detail: "Screenshot: the game's own picture. Colours: soft colours from the cover. Neon: a glowing grid.",
                          selection: $backgroundRaw,
                          options: BackgroundStyle.allCases.map { ($0.rawValue, shortTitle($0)) })
                if layoutRaw == LayoutMode.carousel.rawValue {
                    segmented("Trailer plays in",
                              detail: "Background: behind everything. Banner: in a wide band above the covers.",
                              selection: $videoPositionRaw,
                              options: VideoPosition.allCases.map { ($0.rawValue, $0 == .background ? "Background" : "Banner") })
                }
                detailToggle("Platform badges on covers", detail: "A small console label on each cover.", isOn: $platformBadges)
                detailToggle("Clock and battery", detail: "Time, iPad battery and controller battery in the top corner, instead of the iPad status bar.",
                             isOn: $statusBar)
                detailToggle("Continue playing row", detail: "Recently played games under the Carousel.", isOn: $continueRow)
            }

            Section {
                detailToggle("Background effect", detail: "Light, snow, stars, embers or soft rain over the home screen. Folders can choose their own.",
                             isOn: $ambientEffects)
                if ambientEffects {
                    Picker("Effect", selection: $effectStyleRaw) {
                        ForEach(EffectStyle.allCases) { style in
                            Text(style.title).tag(style.rawValue)
                        }
                    }
                    detailToggle("Use cover colours",
                                 detail: effectCoverColors
                                    ? "The effect takes the colours of the selected game's cover."
                                    : "The effect uses its own colours: white light, white snow, orange embers, pale blue rain.",
                                 isOn: $effectCoverColors)
                }
            } header: {
                Text("Effects")
            }

            Section("Game page") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
                    ForEach(DetailLayout.allCases) { option in
                        DetailThumbnail(layout: option, selected: detailLayoutRaw == option.rawValue) {
                            detailLayoutRaw = option.rawValue
                        }
                    }
                }
                .padding(.vertical, 6)
                Text((DetailLayout(rawValue: detailLayoutRaw) ?? .hero).explanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .animation(.easeInOut, value: detailLayoutRaw)
            }
        }
    }

    private func shortTitle(_ style: BackgroundStyle) -> String {
        switch style {
        case .screenshot: return "Screenshot"
        case .ambience: return "Colours"
        case .neon: return "Neon"
        }
    }

    // MARK: Sound & motion

    private var soundPage: some View {
        Form {
            Section("Sounds") {
                detailToggle("Navigation sounds", detail: "A soft sound when you move between games and when a game starts.",
                             isOn: $navigationSounds)
                if navigationSounds {
                    soundPicker("Moving between games", selection: $navSoundRaw,
                                options: NavSound.allCases.map { ($0.rawValue, $0.title) }) {
                        AmbientAudio.shared.click(force: true)
                    }
                    soundPicker("Starting a game", selection: $launchSoundRaw,
                                options: LaunchSound.allCases.map { ($0.rawValue, $0.title) }) {
                        AmbientAudio.shared.launch(force: true)
                    }
                }
                volumeSlider("Sound effects volume", value: $uiVolume, range: 0...1) {
                    AmbientAudio.shared.click(force: true)
                }
                detailToggle("Startup sound", detail: "Plays when IG Arcade opens.", isOn: $startupSound)
                if startupSound {
                    soundPicker("Startup sound style", selection: $startupSoundRaw,
                                options: StartupSound.allCases.map { ($0.rawValue, $0.title) }) {
                        AmbientAudio.shared.startupChime(force: true)
                    }
                }
            }

            Section("Trailers") {
                detailToggle("Play trailers automatically", detail: "The selected game's trailer starts on the home screen after a moment.",
                             isOn: $autoPreviews)
                detailToggle("Trailer sound", detail: "Off plays trailers muted.", isOn: $previewSound)
                if previewSound {
                    volumeSlider("Trailer volume", value: $previewVolume, range: 0.1...1, preview: nil)
                    detailToggle("Play sound when the iPad is on silent", detail: "Off follows the silent switch and mixes with your music.",
                                 isOn: $trailerIgnoresSilent)
                }
            }

            Section {
                detailToggle("Play theme songs", detail: "The selected game's theme song plays on the home screen, on a loop. Never at the same time as a trailer: games whose trailer plays stay quiet.",
                             isOn: $themeSongs)
                if themeSongs {
                    volumeSlider("Theme song volume", value: $themeVolume, range: 0.1...1, preview: nil)
                    detailToggle("Find theme songs online", detail: "Looks for the game's soundtrack on Apple Music and Deezer and plays their free 30-second preview. Off only plays songs you added in a game's Music page.",
                                 isOn: $themeSearch)
                }
            } header: {
                Text("Theme songs")
            } footer: {
                Text("Add your own MP3 or a link to an audio file in a game's Edit → Music page; your own song is always used first.")
            }

            Section("Background sound") {
                detailToggle("Background sound", detail: "A calm sound under the home screen.", isOn: $ambientSounds)
                soundPicker("Sound", selection: $toneRaw,
                            options: AmbientTone.allCases.map { ($0.rawValue, $0.title) }) {
                    AmbientAudio.shared.previewTone(AmbientTone(rawValue: toneRaw) ?? .warmPad)
                }
            }

            Section("Motion") {
                segmented("Animation", detail: "How much the background zooms and the effects move. Low Power Mode lowers it.",
                          selection: $intensityRaw,
                          options: AnimationIntensity.allCases.map { ($0.rawValue, $0.title) })
                detailToggle("Startup animation", detail: "The IG Arcade logo animation when the app opens.", isOn: $bootAnimation)
                if reduceMotion {
                    Label("Reduce Motion is on in iOS Settings, so background effects and zooming are paused.",
                          systemImage: "figure.walk.motion")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Picker with a ▶ button that plays the chosen sound.
    private func soundPicker(_ title: String, selection: Binding<String>, options: [(String, String)],
                             preview: @escaping () -> Void) -> some View {
        HStack {
            Picker(title, selection: selection) {
                ForEach(options, id: \.0) { option in
                    Text(option.1).tag(option.0)
                }
            }
            Button {
                preview()
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(title.lowercased())")
        }
        .onChange(of: selection.wrappedValue) { _, _ in
            // Hear the new choice straight away.
            DispatchQueue.main.async { preview() }
        }
    }

    private func volumeSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                              preview: (() -> Void)?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            HStack {
                Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                Slider(value: value, in: range, onEditingChanged: { editing in
                    if !editing { preview?() }
                })
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }

    // MARK: Library

    private var libraryPage: some View {
        Form {
            Section {
                Picker(selection: $tapOpensDetails) {
                    Text("Opens details").tag(true)
                    Text("Starts the game").tag(false)
                } label: {
                    rowLabel("Tapping a game", detail: "The Play button always starts the game.")
                }
            }
            Section {
                NavigationLink {
                    FoldersManagerView()
                } label: {
                    LabeledContent {
                        Text(folders.count.counted("folder"))
                    } label: {
                        rowLabel("Folders", detail: "Rename, reorder and delete.")
                    }
                }
                NavigationLink {
                    PlatformLogosView(platforms: platformNames)
                        .environment(\.platformLogos, logoImages)
                } label: {
                    LabeledContent {
                        Text(logos.isEmpty ? "Built-in" : "\(logos.count) custom")
                    } label: {
                        rowLabel("Platform logos", detail: "Use your own logo per platform.")
                    }
                }
                NavigationLink {
                    DuplicatesView()
                } label: {
                    let count = DuplicatesView.groups(in: games).count
                    LabeledContent {
                        Text(count == 0 ? "None" : "\(count) found")
                    } label: {
                        rowLabel("Find duplicates", detail: "Games that are in your library twice.")
                    }
                }
                LabeledContent("Games", value: "\(games.count)")
            }
        }
    }

    // MARK: Launching

    private var launchingPage: some View {
        Form {
            Section {
                detailToggle("Open games directly",
                             detail: "Opens games by their app ID, so the Shortcuts app doesn't appear. Games without an app ID use their URL scheme or Shortcut.",
                             isOn: $directLaunch)
            }
        }
    }

    // MARK: Controller

    private var controllerPage: some View {
        Form {
            Section {
                LabeledContent("Status") {
                    Text(controller.isConnected ? (controller.controllerName ?? "Connected") : "Not connected")
                        .foregroundStyle(controller.isConnected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                detailToggle("Show button hints", detail: "A bar at the bottom with what each button does.", isOn: $showHints)
            }
            Section("Buttons") {
                LabeledContent("D-pad / left stick", value: "Move")
                LabeledContent("A", value: "Play")
                LabeledContent("B", value: "Back / close")
                LabeledContent("Y", value: "Details")
                LabeledContent("X", value: "Add game (Favourite on details)")
                LabeledContent("L / R", value: "Switch tabs")
                LabeledContent("Menu", value: "Settings")
            }
        }
    }

    // MARK: Game info

    private var gameInfoPage: some View {
        Form {
            Section {
                detailToggle("Get game info automatically",
                             detail: "Fills in what's missing for each game from the sources below. Only sharp artwork is used (at least 800 px for covers, 1600 px wide for backgrounds). What you typed is never overwritten. Only game names are sent.",
                             isOn: $autoMedia)
                Button {
                    Task { await refreshAllMedia() }
                } label: {
                    if let progress = refreshProgress {
                        HStack {
                            ProgressView()
                            Text("Updating \(progress.done) of \(progress.total)")
                        }
                    } else {
                        Label("Update all games now", systemImage: "arrow.down.circle")
                    }
                }
                .disabled(refreshProgress != nil || games.isEmpty)
                NavigationLink {
                    ArtworkFixerView()
                } label: {
                    let count = games.filter { $0.coverData == nil || $0.backdropData == nil }.count
                    LabeledContent {
                        Text(count == 0 ? "All done" : count.counted("game"))
                    } label: {
                        rowLabel("Fix missing artwork", detail: "Pick covers and backgrounds from the online gallery.")
                    }
                }
            }

            Section("Sources") {
                detailToggle("Wikipedia", detail: "Release date, genre, developer, publisher, description and cover. Works for most console games.",
                             isOn: $sourceWikipedia)
                detailToggle("Xbox Store", detail: "4K poster and background, 4K screenshots, trailer, description, developer and release date for Xbox and PC games.",
                             isOn: $sourceXbox)
                detailToggle("Steam", detail: "Sharp cover, 4K background, screenshots and trailer, for games that are also sold on PC.",
                             isOn: $sourceSteam)
                detailToggle("Nintendo eShop (Switch & Switch 2)", detail: "Official artwork, description, release date, publisher, genre and PEGI rating.",
                             isOn: $sourceNintendo)
                detailToggle("Retro covers (Libretro)", detail: "Box art and in-game shots for NES to PS2 games. Set the game's platform for this to work.",
                             isOn: $sourceRetro)
                detailToggle("App Store", detail: "Screenshots and preview video for games linked to an App Store app ID.",
                             isOn: $sourceAppStore)
            }

            Section {
                detailToggle("PlayStation Store", detail: "Official trailers for PlayStation games, found through the game's store page listed on Wikidata.",
                             isOn: $sourcePlayStation)
                detailToggle("Internet Archive", detail: "Older trailers (E3, TV spots) for games without a store trailer. Quality varies.",
                             isOn: $sourceArchive)
                detailToggle("YouTube", detail: "Official trailers listed on Wikidata, used last. They play in YouTube's own player, which may show ads, and don't play as a moving background.",
                             isOn: $sourceYouTube)
            } header: {
                Text("More trailer sources")
            } footer: {
                Text("Steam, Xbox and the App Store above also give trailers. Steam is now matched by the game's exact store ID, so remakes like Halo: Combat Evolved Anniversary are found. Pick another trailer in a game's Edit → Trailer page.")
            }
        }
    }

    // MARK: Storage & backup

    private var storagePage: some View {
        Form {
            Section {
                Button {
                    exportBackup()
                } label: {
                    Label("Export backup", systemImage: "square.and.arrow.up")
                }
                .disabled(games.isEmpty)
                Button {
                    showImporter = true
                } label: {
                    Label("Import backup", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("Backup")
            } footer: {
                Text("One file with all games, folders, artwork, play stats, platform logos and settings. Your own videos aren't included.")
            }

            Section {
                LabeledContent("IG Arcade in total", value: MediaStore.formatted(totalSize))
                    .font(.body.weight(.semibold))
                LabeledContent("Game library", value: MediaStore.formatted(librarySize))
                LabeledContent("Your screenshots", value: MediaStore.formatted(screenshotsSize))
                LabeledContent("Your videos", value: MediaStore.formatted(videosSize))
                LabeledContent("Cached images", value: "\(MediaStore.formatted(cacheSize)) of \(MediaStore.formatted(MediaStore.cacheLimit))")
                Button("Clear cached images", role: .destructive) { confirmClearCache = true }
            } header: {
                Text("Storage")
            } footer: {
                Text("Game library is your games with their covers, backgrounds and details. Cached images are downloaded screenshots; they never take more than \(MediaStore.formatted(MediaStore.cacheLimit)), the oldest are removed first.")
            }

            Section {
                if isDeleting {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Deleting…").foregroundStyle(.secondary)
                    }
                } else if let spaceItems {
                    if spaceItems.isEmpty {
                        Text("Nothing bigger than 1 MB.").foregroundStyle(.secondary)
                    }
                    ForEach(spaceItems) { item in
                        HStack(spacing: 8) {
                            Image(systemName: item.isFolder ? "folder.fill" : "doc.fill")
                                .font(.caption)
                                .foregroundStyle(item.isFolder ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            Text(item.name)
                                .font(.footnote.monospaced())
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 8)
                            Text(MediaStore.formatted(item.size))
                                .font(.footnote.monospacedDigit().weight(item.depth == 0 ? .semibold : .regular))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.leading, CGFloat(item.depth) * 16)
                        .accessibilityElement(children: .combine)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if MediaStore.canDelete(item) {
                                Button { pendingDelete = item } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                .tint(.red)
                            }
                        }
                        .contextMenu {
                            if MediaStore.canDelete(item) {
                                Button(role: .destructive) { pendingDelete = item } label: {
                                    Label("Delete \(item.name)", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                if foreignBytes >= 1_000_000 {
                    Button(role: .destructive) { confirmDeleteForeign = true } label: {
                        HStack {
                            Label("Delete files IG Arcade didn't make (\(MediaStore.formatted(foreignBytes)))", systemImage: "trash")
                            if isDeleting {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isDeleting)
                }
                Button {
                    Task { await scanSpace() }
                } label: {
                    HStack {
                        Label(spaceItems == nil ? "Show what's using space" : "Check again", systemImage: "magnifyingglass")
                        if isScanningSpace {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isScanningSpace)
            } header: {
                Text("What's using space")
            } footer: {
                Text("The biggest folders and files IG Arcade keeps on this iPad, also the hidden ones the Files app doesn't show. Swipe left on a file or folder in Documents, tmp or Caches to delete it. Your games, IG Arcade's library, your videos and screenshots can't be deleted here.")
            }
        }
        .alert("Delete \(pendingDelete?.name ?? "")?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
               presenting: pendingDelete) { item in
            Button("Delete \(MediaStore.formatted(item.size))", role: .destructive) {
                Task { await runDelete { MediaStore.delete(item) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("\(item.id)\n\nThis can't be undone. Installed games and IG Arcade's library aren't affected.")
        }
        .alert("Delete files IG Arcade didn't make?", isPresented: $confirmDeleteForeign) {
            Button("Delete \(MediaStore.formatted(foreignBytes))", role: .destructive) {
                Task { await runDelete { MediaStore.deleteForeignFiles() } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Empties the Documents and temporary folders: the Switch game folders and IPA files in the list. This can't be undone. Installed games, IG Arcade's library, your videos and screenshots aren't affected.")
        }
    }

    private func runDelete(_ work: @escaping @Sendable () -> Void) async {
        guard !isDeleting else { return }
        // Let the alert close before the list changes.
        try? await Task.sleep(for: .milliseconds(350))
        isDeleting = true
        spaceItems = nil
        await Task.detached(priority: .userInitiated) { work() }.value
        await scanSpace()
        isDeleting = false
        await measureStorage()
    }

    private func scanSpace() async {
        isScanningSpace = true
        let (items, foreign) = await Task.detached(priority: .userInitiated) {
            (MediaStore.spaceBreakdown(), MediaStore.foreignSize())
        }.value
        spaceItems = items
        foreignBytes = foreign
        isScanningSpace = false
    }

    // MARK: About

    private var aboutPage: some View {
        Form {
            Section {
                LabeledContent("Version", value: appVersion)
                LabeledContent("Build", value: BuildInfo.date.isEmpty ? BuildInfo.commit : "\(BuildInfo.commit) · \(BuildInfo.date)")
                Button {
                    Task {
                        isCheckingUpdate = true
                        update = await UpdateChecker.check(current: version)
                        isCheckingUpdate = false
                    }
                } label: {
                    HStack {
                        Label("Check for updates", systemImage: "arrow.triangle.2.circlepath")
                        if isCheckingUpdate {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isCheckingUpdate)
                if let update {
                    switch update {
                    case .upToDate(let latest):
                        Label("You have the newest version (\(latest)).", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.secondary)
                    case .available(let latest, let url, _):
                        Button {
                            openURL(url)
                        } label: {
                            Label("Version \(latest) is available. Open on GitHub", systemImage: "arrow.down.circle.fill")
                        }
                    case .failed(let reason):
                        Text(reason).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                NavigationLink {
                    ChangelogView()
                } label: {
                    Label("What's new", systemImage: "sparkles")
                }
            }

            Section {
                credit("Wikipedia & Wikidata", detail: "Game descriptions and details, CC BY-SA 4.0.",
                       url: "https://en.wikipedia.org/wiki/Wikipedia:Text_of_the_Creative_Commons_Attribution-ShareAlike_4.0_International_License")
                credit("Steam", detail: "Covers, backgrounds, screenshots and trailers.", url: "https://store.steampowered.com")
                credit("Nintendo", detail: "eShop artwork and details for Switch and Switch 2.", url: "https://www.nintendo.com")
                credit("Libretro thumbnails", detail: "Box art and screenshots for retro consoles.", url: "https://thumbnails.libretro.com")
            } header: {
                Text("Credits")
            } footer: {
                Text("Game names, artwork and logos belong to their owners. IG Arcade isn't affiliated with these services.")
            }
        }
    }

    private func credit(_ title: String, detail: String, url: String) -> some View {
        Button {
            if let link = URL(string: url) { openURL(link) }
        } label: {
            HStack {
                rowLabel(title, detail: detail)
                Spacer()
                Image(systemName: "arrow.up.right.square").foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Row helpers

    private func rowLabel(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func detailToggle(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { rowLabel(title, detail: detail) }
    }

    /// Labelled segmented control with a short explanation.
    private func segmented(_ title: String, detail: String, selection: Binding<String>, options: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            rowLabel(title, detail: detail)
            Picker(title, selection: selection) {
                ForEach(options, id: \.0) { option in
                    Text(option.1).tag(option.0)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.vertical, 2)
    }

    // MARK: - Helpers

    private var platformNames: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for game in games {
            let name = game.platform.trimmed
            if !name.isEmpty, seen.insert(Platforms.key(name)).inserted { result.append(name) }
        }
        return result.sorted()
    }

    private var logoImages: [String: UIImage] {
        var result: [String: UIImage] = [:]
        for logo in logos {
            if let image = MediaStore.image(data: logo.imageData, key: "logo-\(logo.key)", maxPixel: 128) {
                result[logo.key] = image
            }
        }
        return result
    }

    private func measureStorage() async {
        let cacheURL = MediaStore.cacheDirectory
        let videosURL = MediaStore.videosDirectory
        let shotsURL = MediaStore.screenshotsDirectory
        let homeURL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let storeURL = context.container.configurations.first?.url
        let sizes = await Task.detached(priority: .utility) {
            (MediaStore.size(of: cacheURL), MediaStore.size(of: videosURL), MediaStore.size(of: shotsURL),
             MediaStore.databaseSize(storeURL: storeURL), MediaStore.size(of: homeURL))
        }.value
        cacheSize = sizes.0
        videosSize = sizes.1
        screenshotsSize = sizes.2
        librarySize = sizes.3
        totalSize = sizes.4
    }

    private func refreshAllMedia() async {
        let targets = games
        guard !targets.isEmpty else { return }
        refreshProgress = (0, targets.count)
        for (index, game) in targets.enumerated() {
            await MediaFetcher.refresh(game, force: true)
            refreshProgress = (index + 1, targets.count)
        }
        refreshProgress = nil
        message = "Updated \(targets.count.counted("game"))."
        await measureStorage()
    }

    private func exportBackup() {
        do {
            exportDocument = BackupDocument(data: try BackupService.export(games: games, folders: folders, logos: logos))
            showExporter = true
        } catch {
            message = "Couldn't create the backup. \(error.localizedDescription)"
        }
    }

    private func restore(replace: Bool) {
        guard let backup = pendingImport else { return }
        BackupService.restore(backup, replace: replace, existing: games, context: context)
        pendingImport = nil
        message = "Imported \(backup.games.count.counted("game"))."
    }
}

/// About → What's new.
private struct ChangelogView: View {
    var body: some View {
        List {
            ForEach(Changelog.entries, id: \.version) { entry in
                Section("Version \(entry.version)") {
                    ForEach(entry.notes, id: \.self) { note in
                        Label(note, systemImage: "circle.fill")
                            .labelStyle(BulletLabelStyle())
                    }
                }
            }
        }
        .navigationTitle("What's new")
    }
}

private struct BulletLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(.tint).frame(width: 6, height: 6)
            configuration.title
        }
    }
}

/// Small picture of a home-screen layout, for the layout picker.
private struct LayoutThumbnail: View {
    let mode: LayoutMode
    let selected: Bool
    let action: () -> Void

    var body: some View {
        ThumbnailButton(title: mode.title, selected: selected, action: action) { preview }
    }

    private func block(_ w: CGFloat, _ h: CGFloat, highlighted: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(highlighted ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.35)))
            .frame(width: w, height: h)
    }

    @ViewBuilder
    private var preview: some View {
        switch mode {
        case .carousel:
            HStack(spacing: 5) {
                block(14, 26)
                block(22, 40, highlighted: selected)
                block(14, 26)
            }
        case .library:
            VStack(spacing: 4) {
                HStack(spacing: 4) { block(16, 20); block(16, 20); block(16, 20); block(16, 20) }
                HStack(spacing: 4) { block(16, 20); block(16, 20, highlighted: selected); block(16, 20); block(16, 20) }
            }
        case .hero:
            VStack(spacing: 5) {
                block(78, 30, highlighted: selected)
                HStack(spacing: 4) { block(14, 14); block(14, 14); block(14, 14); block(14, 14); block(14, 14) }
            }
        case .split:
            HStack(spacing: 6) {
                VStack(spacing: 3) { block(34, 8, highlighted: selected); block(34, 8); block(34, 8); block(34, 8) }
                block(30, 44)
            }
        case .showcase:
            HStack(spacing: 6) {
                VStack(spacing: 4) {
                    HStack(spacing: 4) { block(12, 16, highlighted: selected); block(12, 16); block(12, 16) }
                    HStack(spacing: 4) { block(12, 16); block(12, 16); block(12, 16) }
                }
                VStack(spacing: 3) { block(32, 18, highlighted: selected); block(32, 6); block(32, 6); block(32, 6) }
            }
        }
    }
}

/// Small picture of a game page layout.
private struct DetailThumbnail: View {
    let layout: DetailLayout
    let selected: Bool
    let action: () -> Void

    var body: some View {
        ThumbnailButton(title: layout.title, selected: selected, action: action) { preview }
    }

    private func block(_ w: CGFloat, _ h: CGFloat, highlighted: Bool = false, radius: CGFloat = 3) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(highlighted ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.35)))
            .frame(width: w, height: h)
    }

    @ViewBuilder
    private var preview: some View {
        switch layout {
        case .hero:
            VStack(alignment: .leading, spacing: 4) {
                ZStack(alignment: .bottomLeading) {
                    block(84, 36, radius: 4).opacity(0.6)
                    HStack(spacing: 4) {
                        block(12, 16)
                        block(18, 6, highlighted: selected)
                    }
                    .padding(4)
                }
                HStack(spacing: 3) { block(20, 8); block(20, 8); block(20, 8); block(20, 8) }
            }
        case .theatre:
            VStack(spacing: 4) {
                ZStack {
                    block(70, 34, radius: 4)
                    Image(systemName: "play.fill").font(.system(size: 10)).foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.white))
                }
                HStack(spacing: 4) { block(10, 14); block(40, 5); block(14, 6, highlighted: selected) }
            }
        case .tabs:
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) { block(12, 16); block(30, 6) }
                HStack(spacing: 3) { block(18, 6, highlighted: selected); block(18, 6); block(18, 6); block(18, 6) }
                block(84, 20)
            }
        case .panel:
            HStack(spacing: 0) {
                block(52, 50, radius: 4).opacity(0.6)
                VStack(alignment: .leading, spacing: 3) {
                    block(22, 6); block(26, 4); block(26, 4); block(16, 6, highlighted: selected)
                }
                .frame(width: 32, height: 50)
                .background(Color.white.opacity(0.15))
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }
}

private struct ThumbnailButton<Preview: View>: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let preview: () -> Preview

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                preview()
                    .frame(maxWidth: .infinity)
                    .frame(height: 74)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.12)),
                                          lineWidth: selected ? 3 : 1)
                    }
                Text(title)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
