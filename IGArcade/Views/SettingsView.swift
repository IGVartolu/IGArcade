import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var controller: ControllerManager

    @Query(sort: Game.librarySort) private var games: [Game]
    @Query(sort: [SortDescriptor(\GameFolder.sortOrder), SortDescriptor(\GameFolder.createdAt)]) private var folders: [GameFolder]
    @Query private var logos: [PlatformLogo]

    @AppStorage(AppSettings.layoutMode) private var layoutRaw = LayoutMode.carousel.rawValue
    @AppStorage(AppSettings.backgroundStyle) private var backgroundRaw = BackgroundStyle.screenshot.rawValue
    @AppStorage(AppSettings.showControllerHints) private var showHints = true
    @AppStorage(AppSettings.directLaunch) private var directLaunch = true
    @AppStorage(AppSettings.autoPreviews) private var autoPreviews = false
    @AppStorage(AppSettings.ambientEffects) private var ambientEffects = true
    @AppStorage(AppSettings.ambientSounds) private var ambientSounds = false
    @AppStorage(AppSettings.animationIntensity) private var intensityRaw = AnimationIntensity.full.rawValue
    @AppStorage(AppSettings.autoMedia) private var autoMedia = true
    @AppStorage(AppSettings.tapOpensDetails) private var tapOpensDetails = true
    @AppStorage(AppSettings.bootAnimation) private var bootAnimation = true
    @AppStorage(AppSettings.previewSound) private var previewSound = true
    @AppStorage(AppSettings.platformBadges) private var platformBadges = true
    @AppStorage(AppSettings.navigationSounds) private var navigationSounds = true
    @AppStorage(AppSettings.videoPosition) private var videoPositionRaw = VideoPosition.background.rawValue

    @State private var exportDocument: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingImport: BackupFile?
    @State private var message: String?

    @State private var cacheSize: Int64 = 0
    @State private var videosSize: Int64 = 0
    @State private var confirmClearCache = false
    @State private var refreshProgress: (done: Int, total: Int)?
    @State private var idProgress: (done: Int, total: Int)?

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Interface") {
                    optionPicker(selection: $layoutRaw, options: LayoutMode.allCases.map {
                        OptionItem(id: $0.rawValue, title: $0.title, subtitle: $0.subtitle, icon: $0.icon)
                    })
                }

                Section {
                    optionPicker(selection: $backgroundRaw, options: BackgroundStyle.allCases.map {
                        OptionItem(id: $0.rawValue, title: $0.title, subtitle: $0.subtitle, icon: $0.icon)
                    })
                } header: {
                    Text("Background")
                } footer: {
                    Text("Game screenshot uses each game's background image. Games without one show colour ambience.")
                }

                Section {
                    optionPicker(selection: $videoPositionRaw, options: VideoPosition.allCases.map {
                        OptionItem(id: $0.rawValue, title: $0.title, subtitle: $0.subtitle, icon: $0.icon)
                    })
                } header: {
                    Text("Video position")
                } footer: {
                    Text("Applies to the Console carousel. Tap the full-screen button next to Play to watch a video full screen.")
                }

                previewsSection
                homeSection
                librarySection
                mediaSection

                Section {
                    Toggle("Open games directly", isOn: $directLaunch)
                    Button {
                        testDirectLaunch()
                    } label: {
                        Label("Test direct launch with Safari", systemImage: "safari")
                    }
                    Button {
                        let count = Launcher.installedApps().count
                        let list = count > 0
                            ? "iOS shares the app list: IG Arcade sees \(count) installed apps. Use \"Choose from installed apps\" in Edit."
                            : "iOS doesn't share the full app list."
                        let check = Launcher.canCheckInstalled
                            ? "IG Arcade can check single app IDs, so \"Find app IDs automatically\" and the Installed labels work."
                            : "iOS doesn't answer single app ID checks either. Use \"Read app ID from IPA file\" in Edit, or type the ID."
                        message = "\(list) \(check)"
                    } label: {
                        Label("Check what iOS allows", systemImage: "checklist")
                    }
                    Button {
                        Task { await findAppIDs() }
                    } label: {
                        if let progress = idProgress {
                            HStack {
                                ProgressView()
                                Text("Checking \(progress.done) of \(progress.total)")
                            }
                        } else {
                            Label("Find app IDs automatically", systemImage: "wand.and.stars")
                        }
                    }
                    .disabled(idProgress != nil)
                } header: {
                    Text("Launching")
                } footer: {
                    Text("Opens games by their app ID, without the Shortcuts app appearing. This uses a hidden iOS feature, so it may not work on every iOS version. If it fails, the URL scheme or Shortcut is used.")
                }

                backupSection

                Section {
                    LabeledContent("Status") {
                        Text(controller.isConnected ? (controller.controllerName ?? "Connected") : "Not connected")
                            .foregroundStyle(controller.isConnected ? Theme.accentAlt : .secondary)
                    }
                    Toggle("Show controller hints", isOn: $showHints)
                } header: {
                    Text("Controller")
                } footer: {
                    Text("D-pad or left stick to move, A to play, B to close, Y for details, X to add, L/R to switch tabs, Menu for settings. On the detail screen X toggles Favourite.")
                }

                Section("Adding a game with a Shortcut") {
                    ShortcutHowTo()
                        .padding(.vertical, 4)
                }

                Section("About") {
                    LabeledContent("Version", value: appVersion)
                    LabeledContent("Games", value: "\(games.count)")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileExporter(isPresented: $showExporter, document: exportDocument, contentType: .json,
                          defaultFilename: BackupService.defaultFilename) { result in
                switch result {
                case .success: message = "Backup saved."
                case .failure(let error): message = "Couldn't save the backup. \(error.localizedDescription)"
                }
            }
            .confirmationDialog("Clear cached media?", isPresented: $confirmClearCache, titleVisibility: .visible) {
                Button("Clear cache", role: .destructive) {
                    MediaStore.clearCache()
                    Task { await measureStorage() }
                }
            } message: {
                Text("Removes downloaded screenshots. They download again when needed. Your own videos, artwork and background images are kept.")
            }
        }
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
        .confirmationDialog(importTitle,
                            isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
                            titleVisibility: .visible) {
            Button("Add to my library") { restore(replace: false) }
            Button("Replace my library", role: .destructive) { restore(replace: true) }
            Button("Cancel", role: .cancel) { pendingImport = nil }
        } message: {
            Text("Add keeps your current games and updates matching ones. Replace deletes your current games first.")
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .task { await measureStorage() }
    }

    // MARK: - Sections

    private var previewsSection: some View {
        Section {
            Toggle("Play trailers automatically", isOn: $autoPreviews)
            Toggle("Preview sound", isOn: $previewSound)
            Toggle("Ambient effects", isOn: $ambientEffects)
            Toggle("Navigation sounds", isOn: $navigationSounds)
            Toggle("Ambient background tone", isOn: $ambientSounds)
            Picker("Animation", selection: $intensityRaw) {
                ForEach(AnimationIntensity.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Previews and effects")
        } footer: {
            Text("Selecting a game shows its background image; tap Trailer to watch the video. Turn on Play trailers automatically to have the trailer start as soon as you select a game. With Preview sound on, videos play with sound, also in silent mode; turn it off for silent previews. Ambient effects add drifting light particles; navigation sounds play a soft tick when you move between games and a whoosh when one launches; the ambient background tone adds a soft hum. In Low Power Mode previews pause and animation is reduced.")
        }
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

    private var librarySection: some View {
        Section {
            Toggle("Platform badges on covers", isOn: $platformBadges)
            NavigationLink {
                PlatformLogosView(platforms: platformNames)
                    .environment(\.platformLogos, logoImages)
            } label: {
                LabeledContent("Platform logos", value: logos.isEmpty ? "Built-in" : "\(logos.count) custom")
            }
            LabeledContent("Folders", value: "\(folders.count)")
        } header: {
            Text("Library")
        } footer: {
            Text("Make and edit folders with the + Folder chip on the home screen, or from a game's menu. Hold a folder chip to edit or delete it.")
        }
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

    private var homeSection: some View {
        Section {
            Toggle("Tap opens detail screen", isOn: $tapOpensDetails)
            Toggle("Startup animation", isOn: $bootAnimation)
        } header: {
            Text("Home screen")
        } footer: {
            Text("With the detail screen off, tapping a selected game starts it. The Play button always starts the game.")
        }
    }

    private var mediaSection: some View {
        Section {
            Toggle("Get media automatically", isOn: $autoMedia)
            Button {
                Task { await refreshAllMedia() }
            } label: {
                if let progress = refreshProgress {
                    HStack {
                        ProgressView()
                        Text("Updating \(progress.done) of \(progress.total)")
                    }
                } else {
                    Label("Update media for all games", systemImage: "arrow.down.circle")
                }
            }
            .disabled(refreshProgress != nil || games.isEmpty)
            LabeledContent("Cached screenshots", value: MediaStore.formatted(cacheSize))
            LabeledContent("Your videos", value: MediaStore.formatted(videosSize))
            Button("Clear cached media", role: .destructive) { confirmClearCache = true }
        } header: {
            Text("Media and storage")
        } footer: {
            Text("Automatic media fills in release date, genre, developer, publisher and description from Wikipedia for every game, plus App Store screenshots and preview video for games with an app ID. Only game names and app IDs are sent. To replace a game's artwork or video, open the game and tap Edit.")
        }
    }

    private var backupSection: some View {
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
            Text("Saves all games, artwork, background images, play stats, favourites and settings to one file. Your own videos aren't included, to keep the file small. Your shortcuts stay in the Shortcuts app and sync with iCloud; the backup keeps which shortcut each game uses.")
        }
    }

    private var importTitle: String {
        let count = pendingImport?.games.count ?? 0
        return count == 1 ? "Import 1 game?" : "Import \(count) games?"
    }

    // MARK: - Option picker

    private struct OptionItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
    }

    private func optionPicker(selection: Binding<String>, options: [OptionItem]) -> some View {
        Picker("Option", selection: selection) {
            ForEach(options) { option in
                HStack(spacing: 14) {
                    Image(systemName: option.icon)
                        .font(.title3)
                        .foregroundStyle(Theme.accentGradient)
                        .frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(option.title).font(.body.weight(.semibold))
                        Text(option.subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tag(option.id)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }

    // MARK: - Actions

    /// For games without an app ID: searches the App Store by name and keeps a result only
    /// when iOS confirms that app ID is installed on this iPad, so it never guesses wrong.
    private func findAppIDs() async {
        let targets = games.filter { $0.bundleID.trimmed.isEmpty }
        guard !targets.isEmpty else {
            message = "All games already have an app ID."
            return
        }
        guard Launcher.canCheckInstalled else {
            message = "iOS doesn't let IG Arcade check which apps are installed, so app IDs can't be found automatically. Open a game, tap Edit, and use \"Read app ID from IPA file\" or type the ID."
            return
        }
        let installed = Launcher.installedApps()
        var found: [String] = []
        idProgress = (0, targets.count)
        for (index, game) in targets.enumerated() {
            if let match = installed.first(where: { $0.name.localizedCaseInsensitiveCompare(game.name) == .orderedSame }) {
                game.bundleID = match.bundleID
                found.append(game.name)
            } else if let results = try? await AppStoreSearch.search(game.name),
                      let match = results.first(where: { Launcher.isInstalled(bundleID: $0.bundleId) == true }) {
                game.bundleID = match.bundleId
                if game.platform.trimmed.isEmpty { game.platform = "iOS" }
                found.append(game.name)
            }
            idProgress = (index + 1, targets.count)
        }
        try? context.save()
        idProgress = nil
        let missing = targets.count - found.count
        if found.isEmpty {
            message = "No app IDs found. Sideloaded games often have a changed ID; open the game, tap Edit, and use \"Read app ID from IPA file\" or type the ID from FlareStore."
        } else {
            message = "Found app IDs for \(found.joined(separator: ", "))." + (missing > 0 ? " \(missing) game(s) still need one: use \"Read app ID from IPA file\" in Edit." : "")
        }
    }

    /// Safari is always installed, so this shows whether iOS allows opening apps by ID at all.
    private func testDirectLaunch() {
        if !Launcher.openApp(bundleID: "com.apple.mobilesafari") {
            message = "iOS blocked direct launch on this iPad. Games will open through their URL scheme or Shortcut instead."
        }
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
