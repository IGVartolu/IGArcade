import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// The pages in the Settings sidebar.
enum SettingsPage: String, CaseIterable, Identifiable, Hashable {
    case appearance, soundMotion, library, stats, media, launching, backup, controller, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "Appearance"
        case .soundMotion: return "Sound & motion"
        case .library: return "Library"
        case .stats: return "Stats"
        case .media: return "Media & storage"
        case .launching: return "Launching"
        case .backup: return "Backup"
        case .controller: return "Controller"
        case .about: return "About"
        }
    }

    var icon: String {
        switch self {
        case .appearance: return "rectangle.on.rectangle"
        case .soundMotion: return "speaker.wave.2.fill"
        case .library: return "square.grid.2x2.fill"
        case .stats: return "chart.bar.fill"
        case .media: return "arrow.down.circle.fill"
        case .launching: return "arrow.right.circle.fill"
        case .backup: return "externaldrive.fill"
        case .controller: return "gamecontroller.fill"
        case .about: return "info.circle.fill"
        }
    }
}

/// Settings in the iPad style: categories in a sidebar, the chosen page on the right.
/// In a narrow window it becomes a normal list that opens each page.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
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
    @AppStorage(AppSettings.navigationSounds) private var navigationSounds = true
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
    @State private var confirmClearCache = false
    @State private var refreshProgress: (done: Int, total: Int)?

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? version : "\(version) (\(build))"
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(SettingsPage.allCases, selection: $page) { item in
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
        .confirmationDialog(importTitle,
                            isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
                            titleVisibility: .visible) {
            Button("Add to my library") { restore(replace: false) }
            Button("Replace my library", role: .destructive) { restore(replace: true) }
            Button("Cancel", role: .cancel) { pendingImport = nil }
        } message: {
            Text("Add keeps your current games and updates matching ones. Replace deletes your current games first.")
        }
        .confirmationDialog("Clear cached screenshots?", isPresented: $confirmClearCache, titleVisibility: .visible) {
            Button("Clear cache", role: .destructive) {
                MediaStore.clearCache()
                Task { await measureStorage() }
            }
        } message: {
            Text("Removes downloaded screenshots. They download again when needed. Your own videos, artwork and background images are kept.")
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .task { await measureStorage() }
    }

    // MARK: - Pages

    @ViewBuilder
    private func content(for page: SettingsPage) -> some View {
        switch page {
        case .appearance: appearancePage
        case .soundMotion: soundPage
        case .library: libraryPage
        case .stats: StatsView()
        case .media: mediaPage
        case .launching: launchingPage
        case .backup: backupPage
        case .controller: controllerPage
        case .about: aboutPage
        }
    }

    private var appearancePage: some View {
        Form {
            Section("Interface") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
                    ForEach(LayoutMode.allCases) { mode in
                        LayoutThumbnail(mode: mode, selected: layoutRaw == mode.rawValue) {
                            layoutRaw = mode.rawValue
                        }
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                Picker("Background", selection: $backgroundRaw) {
                    ForEach(BackgroundStyle.allCases) { style in
                        Text(shortTitle(style)).tag(style.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                Picker("Video position", selection: $videoPositionRaw) {
                    ForEach(VideoPosition.allCases) { position in
                        Text(position == .background ? "Background" : "Banner").tag(position.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                Toggle("Platform badges on covers", isOn: $platformBadges)
                Toggle("Clock and battery on the home screen", isOn: $statusBar)
                Toggle("Continue playing row", isOn: $continueRow)
            } header: {
                Text("Look")
            } footer: {
                Text("Background: the game's screenshot, colours from its cover, or a neon grid. Video position applies to the Console carousel. Clock and battery shows the time, the iPad's battery and each controller's battery in the top corner, instead of the iPad status bar. Continue playing adds a row of recently played games under the Console carousel.")
            }

            Section {
                Picker("Game page", selection: $detailLayoutRaw) {
                    ForEach(DetailLayout.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Game page")
            } footer: {
                Text((DetailLayout(rawValue: detailLayoutRaw) ?? .hero).explanation + " Your choice is remembered.")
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

    private var soundPage: some View {
        Form {
            Section {
                Toggle("Navigation sounds", isOn: $navigationSounds)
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
            } header: {
                Text("Navigation")
            } footer: {
                Text("Tap ▶ to hear a sound.")
            }

            Section("Startup") {
                Toggle("Startup sound", isOn: $startupSound)
                if startupSound {
                    soundPicker("Sound", selection: $startupSoundRaw,
                                options: StartupSound.allCases.map { ($0.rawValue, $0.title) }) {
                        AmbientAudio.shared.startupChime(force: true)
                    }
                }
            }

            Section {
                Toggle("Trailer sound", isOn: $previewSound)
                if previewSound {
                    HStack {
                        Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                        Slider(value: $previewVolume, in: 0.1...1)
                        Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Trailer volume")
                }
            } header: {
                Text("Trailers")
            } footer: {
                Text("Trailer sound also plays when the iPad is set to silent.")
            }

            Section("Background sound") {
                Toggle("Background sound", isOn: $ambientSounds)
                soundPicker("Sound", selection: $toneRaw,
                            options: AmbientTone.allCases.map { ($0.rawValue, $0.title) }) {
                    AmbientAudio.shared.previewTone(AmbientTone(rawValue: toneRaw) ?? .warmPad)
                }
            }

            Section {
                Toggle("Ambient effects", isOn: $ambientEffects)
                if ambientEffects {
                    Picker("Effect", selection: $effectStyleRaw) {
                        ForEach(EffectStyle.allCases) { style in
                            Text(style.title).tag(style.rawValue)
                        }
                    }
                    Toggle(isOn: $effectCoverColors) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Use cover colours")
                            Text(effectCoverColors
                                 ? "The effect takes the colours of the selected game's cover and changes with it."
                                 : "The effect uses its own colours: white light, white snow, orange embers.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Toggle("Play trailers automatically", isOn: $autoPreviews)
                Toggle("Startup animation", isOn: $bootAnimation)
                Picker("Animation", selection: $intensityRaw) {
                    ForEach(AnimationIntensity.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Motion")
            } footer: {
                Text("Ambient effects move over the home screen background. In Low Power Mode trailers pause and animation is reduced.")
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

    private var libraryPage: some View {
        Form {
            Section {
                Toggle("Tap opens detail screen", isOn: $tapOpensDetails)
            } footer: {
                Text("With this off, tapping a selected game starts it. The Play button always starts the game.")
            }
            Section {
                NavigationLink {
                    PlatformLogosView(platforms: platformNames)
                        .environment(\.platformLogos, logoImages)
                } label: {
                    LabeledContent("Platform logos", value: logos.isEmpty ? "Built-in" : "\(logos.count) custom")
                }
                NavigationLink {
                    DuplicatesView()
                } label: {
                    let count = DuplicatesView.groups(in: games).count
                    LabeledContent("Find duplicates", value: count == 0 ? "None" : "\(count) found")
                }
                LabeledContent("Folders", value: "\(folders.count)")
                LabeledContent("Games", value: "\(games.count)")
            } footer: {
                Text("Make folders with the + Folder chip on the home screen or from a game's menu. Hold a folder chip to edit or delete it.")
            }
        }
    }

    private var mediaPage: some View {
        Form {
            Section {
                Toggle("Get game info automatically", isOn: $autoMedia)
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
            } footer: {
                Text("Fills in what's missing for each game from the sources below. What you typed yourself is never overwritten. Only game names are sent.")
            }

            Section {
                NavigationLink {
                    ArtworkFixerView()
                } label: {
                    let count = games.filter { $0.coverData == nil || $0.backdropData == nil }.count
                    LabeledContent("Fix missing artwork", value: count == 0 ? "All done" : "\(count) games")
                }
            } footer: {
                Text("Goes through games without a cover or background image and lets you pick one from the online gallery.")
            }

            Section {
                sourceToggle("Wikipedia", detail: "Release date, genre, developer, publisher, description and cover. Works for most console games.",
                             isOn: $sourceWikipedia)
                sourceToggle("Steam", detail: "Sharp cover, 4K background, screenshots and trailer, for games that are also sold on PC.",
                             isOn: $sourceSteam)
                sourceToggle("Nintendo eShop (Switch & Switch 2)", detail: "Official artwork, description, release date, publisher, genre and PEGI rating for Nintendo Switch and Switch 2 games.",
                             isOn: $sourceNintendo)
                sourceToggle("Retro covers (Libretro)", detail: "Box art and in-game shots for NES to PS2 games. Set the game's platform for this to work.",
                             isOn: $sourceRetro)
                sourceToggle("App Store", detail: "Screenshots and preview video for games linked to an App Store app ID. Off by default.",
                             isOn: $sourceAppStore)
            } header: {
                Text("Sources")
            }

            Section("Storage") {
                LabeledContent("Cached screenshots", value: MediaStore.formatted(cacheSize))
                LabeledContent("Your videos", value: MediaStore.formatted(videosSize))
                Button("Clear cached screenshots", role: .destructive) { confirmClearCache = true }
            }
        }
    }

    private func sourceToggle(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var launchingPage: some View {
        Form {
            Section {
                Toggle("Open games directly", isOn: $directLaunch)
            } footer: {
                Text("Opens games by their app ID, so the Shortcuts app doesn't appear. Games without an app ID open through their URL scheme or Shortcut. Set these per game in Edit.")
            }
        }
    }

    private var backupPage: some View {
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
            } footer: {
                Text("One file with all games, folders, artwork, background images, play stats, platform logos and settings. Your own videos aren't included, to keep the file small.")
            }
        }
    }

    private var controllerPage: some View {
        Form {
            Section {
                LabeledContent("Status") {
                    Text(controller.isConnected ? (controller.controllerName ?? "Connected") : "Not connected")
                        .foregroundStyle(controller.isConnected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                Toggle("Show button hints", isOn: $showHints)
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

    private var aboutPage: some View {
        Form {
            Section {
                LabeledContent("Version", value: appVersion)
                LabeledContent("Games", value: "\(games.count)")
                LabeledContent("Folders", value: "\(folders.count)")
            }
        }
    }

    // MARK: - Helpers

    private var importTitle: String {
        let count = pendingImport?.games.count ?? 0
        return count == 1 ? "Import 1 game?" : "Import \(count) games?"
    }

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
        let sizes = await Task.detached(priority: .utility) {
            (MediaStore.size(of: cacheURL), MediaStore.size(of: videosURL))
        }.value
        cacheSize = sizes.0
        videosSize = sizes.1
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
        message = targets.count == 1 ? "Updated 1 game." : "Updated \(targets.count) games."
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
        message = backup.games.count == 1 ? "Imported 1 game." : "Imported \(backup.games.count) games."
    }
}

/// Small picture of a home-screen layout, for the Interface picker.
private struct LayoutThumbnail: View {
    let mode: LayoutMode
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                preview
                    .frame(maxWidth: .infinity)
                    .frame(height: 74)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.12)),
                                          lineWidth: selected ? 3 : 1)
                    }
                Text(shortName)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var shortName: String {
        switch mode {
        case .carousel: return "Carousel"
        case .library: return "Library"
        case .hero: return "Hero"
        case .split: return "List"
        }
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
        }
    }
}
