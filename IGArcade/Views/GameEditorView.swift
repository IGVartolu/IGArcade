import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers
import AVFoundation

/// Add or edit a game: App Store lookup, artwork, video, details and how it launches.
struct GameEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Query(sort: [SortDescriptor(\GameFolder.sortOrder), SortDescriptor(\GameFolder.createdAt)]) private var folders: [GameFolder]

    let game: Game?
    let onDeleted: (() -> Void)?

    @State private var name: String
    @State private var platform: String
    @State private var isFavorite: Bool
    @State private var folderIDs: Set<String>
    @State private var bundleID: String
    @State private var urlScheme: String
    @State private var shortcutName: String
    @State private var coverData: Data?
    @State private var backdropData: Data?
    @State private var previewVideoURL: String
    @State private var localVideoName: String
    @State private var linkedApp: AppStoreApp?
    @State private var genre: String
    @State private var developer: String
    @State private var appDescription: String
    @State private var publisher: String
    @State private var releaseDate: Date?
    @State private var wikidataID: String
    @State private var showInfoSearch = false
    @State private var suggestions: [GameInfoCandidate] = []
    @State private var isSuggesting = false
    /// Name at the moment a suggestion was picked; suggestions hide until the name changes again.
    @State private var pickedName: String
    @State private var pickedID: String?
    @State private var showCoverPhotos = false
    @State private var showBackdropPhotos = false
    @State private var findArtwork: ArtworkPickerView.Target?
    @State private var showOtherLaunch: Bool
    @State private var showMoreDetails: Bool
    @State private var isFindingArt = false
    @State private var confirmDiscard = false
    @State private var initialSnapshot: [String]?
    @FocusState private var nameFocused: Bool
    @State private var isLoadingInfo = false
    @State private var infoMessage: String?
    @State private var screenshotURLs: [String]
    @State private var screenshotItems: [PhotosPickerItem] = []
    @State private var isAddingScreenshots = false

    @State private var searchTerm = ""
    @State private var results: [AppStoreApp] = []
    @State private var isSearching = false
    @State private var isDownloading = false
    @State private var searchMessage: String?
    @State private var videoMessage: String?

    @State private var coverItem: PhotosPickerItem?
    @State private var backdropItem: PhotosPickerItem?
    @State private var videoItem: PhotosPickerItem?
    @State private var importTarget: ImportTarget?
    /// The target of the picker that just closed. SwiftUI sets isPresented to false (which clears
    /// importTarget) before it calls the completion handler, so the handler reads this instead.
    @State private var closingImportTarget: ImportTarget?
    @State private var testMessage: String?
    @State private var confirmDelete = false
    @State private var saved = false
    @State private var showInstalledApps = false

    private enum ImportTarget { case cover, backdrop, video, ipa, screenshots, theme }

    @State private var themeURL: String
    @State private var themeTitle: String
    @State private var localThemeName: String
    @State private var themeStart: Double
    @State private var themeEnd: Double
    @State private var themeGain: Double
    @State private var themeDuration: Double?
    @State private var themeCandidates: [ThemeCandidate] = []
    @State private var isFindingThemes = false
    @State private var themeMessage: String?
    @State private var themeLink = ""
    @State private var trailerCandidates: [TrailerCandidate] = []
    @State private var isFindingTrailers = false
    @State private var trailerMessage: String?
    @State private var youTubeLink = ""
    @State private var showScreenshotPhotos = false

    @State private var ipaMessage: String?
    @State private var isReadingIPA = false

    private var importTypes: [UTType] {
        switch importTarget {
        case .video: return [.movie]
        case .ipa: return [UTType(filenameExtension: "ipa") ?? .data, .zip, .data]
        case .theme: return [.audio, .mp3, .mpeg4Audio]
        default: return [.image]
        }
    }

    private let platformSuggestions = Platforms.suggestions

    init(game: Game?, startOnArtwork: Bool = false, onDeleted: (() -> Void)? = nil) {
        _page = State(initialValue: startOnArtwork ? .art : nil)
        self.game = game
        self.onDeleted = onDeleted
        _name = State(initialValue: game?.name ?? "")
        _platform = State(initialValue: game?.platform ?? "")
        _isFavorite = State(initialValue: game?.isFavorite ?? false)
        _folderIDs = State(initialValue: Set(game?.folderIDs ?? []))
        _bundleID = State(initialValue: game?.bundleID ?? "")
        _urlScheme = State(initialValue: game?.urlScheme ?? "")
        _shortcutName = State(initialValue: game?.shortcutName ?? "")
        _coverData = State(initialValue: game?.coverData)
        _backdropData = State(initialValue: game?.backdropData)
        _previewVideoURL = State(initialValue: game?.previewVideoURL ?? "")
        _localVideoName = State(initialValue: game?.localVideoName ?? "")
        _searchTerm = State(initialValue: game?.name ?? "")
        _genre = State(initialValue: game?.genre ?? "")
        _developer = State(initialValue: game?.developer ?? "")
        _appDescription = State(initialValue: game?.appDescription ?? "")
        _publisher = State(initialValue: game?.publisher ?? "")
        _releaseDate = State(initialValue: game?.releaseDate)
        _wikidataID = State(initialValue: game?.wikidataID ?? "")
        _pickedName = State(initialValue: game?.name ?? "")
        _showMoreDetails = State(initialValue: game != nil)
        _showOtherLaunch = State(initialValue: !(game?.urlScheme ?? "").trimmed.isEmpty
                                 || !(game?.shortcutName ?? "").trimmed.isEmpty)
        _screenshotURLs = State(initialValue: game?.screenshotURLs ?? [])
        _themeURL = State(initialValue: game?.themeURL ?? "")
        _themeTitle = State(initialValue: game?.themeTitle ?? "")
        _localThemeName = State(initialValue: game?.localThemeName ?? "")
        _themeStart = State(initialValue: game?.themeStart ?? 0)
        _themeEnd = State(initialValue: game?.themeEnd ?? 0)
        _themeGain = State(initialValue: game?.themeGain ?? 1)
    }

    private var canSave: Bool {
        !name.trimmed.isEmpty && (!bundleID.trimmed.isEmpty || !urlScheme.trimmed.isEmpty || !shortcutName.trimmed.isEmpty)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                if geo.size.width > 620 {
                    HStack(spacing: 0) {
                        sidebar
                            .frame(width: min(300, geo.size.width * 0.36))
                        Divider()
                        pageForm
                    }
                } else {
                    VStack(spacing: 0) {
                        compactPages
                        pageForm
                    }
                }
            }
            .navigationTitle(game == nil ? "Add Game" : "Edit Game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if isDirty { confirmDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if game == nil {
                        // Tap saves; long press offers "Save & add another".
                        Menu {
                            Button("Save & add another", systemImage: "plus") { save(addAnother: true) }
                        } label: {
                            Text("Save").bold()
                        } primaryAction: {
                            save()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!canSave)
                    } else {
                        Button { save() } label: { Text("Save").bold() }
                            .buttonStyle(.borderedProminent)
                            .disabled(!canSave)
                    }
                }
            }
            .interactiveDismissDisabled(isDirty)
            .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
            .onAppear {
                if initialSnapshot == nil { initialSnapshot = snapshot }
            }
            .onChange(of: coverItem) { _, item in loadPhoto(item, into: .cover) }
            .onChange(of: backdropItem) { _, item in loadPhoto(item, into: .backdrop) }
            .photosPicker(isPresented: $showCoverPhotos, selection: $coverItem, matching: .images)
            .photosPicker(isPresented: $showBackdropPhotos, selection: $backdropItem, matching: .images)
            .photosPicker(isPresented: $showScreenshotPhotos, selection: $screenshotItems, maxSelectionCount: 10, matching: .images)
            .task(id: name) { await suggest(for: name) }
            .onChange(of: videoItem) { _, item in loadVideo(item) }
            .onChange(of: screenshotItems) { _, items in addScreenshots(items) }
            .fileImporter(isPresented: Binding(get: { importTarget != nil },
                                               set: { if !$0, let current = importTarget {
                                                   closingImportTarget = current
                                                   importTarget = nil
                                               } }),
                          allowedContentTypes: importTypes,
                          allowsMultipleSelection: importTarget == .screenshots) { result in
                let target = importTarget ?? closingImportTarget
                importTarget = nil
                closingImportTarget = nil
                if case .failure(let error) = result, target == .ipa {
                    ipaMessage = "Couldn't open that file. \(error.localizedDescription)"
                }
                guard case .success(let urls) = result, let url = urls.first, let target else { return }
                if target == .screenshots {
                    addScreenshotFiles(urls)
                    return
                }
                if target == .theme {
                    storeTheme(from: url)
                    return
                }
                if target == .ipa {
                    readIPA(url)
                    return
                }
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                if target == .video {
                    storeVideo(from: url)
                } else if let data = try? Data(contentsOf: url) {
                    storeImage(data, into: target)
                }
            }
            .confirmationDialog("Delete \(name.trimmed.isEmpty ? "this game" : name.trimmed)?",
                                isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) { deleteGame() }
            } message: {
                Text("The shortcut in the Shortcuts app is not deleted.")
            }
            .onDisappear(perform: cleanUpUnsavedVideo)
            .sheet(isPresented: $showInfoSearch) {
                GameInfoSearchView(initialQuery: name.trimmed.isEmpty ? searchTerm : name.trimmed) { candidate in
                    loadInfo(candidate)
                }
            }
            .sheet(item: $findArtwork) { target in
                ArtworkPickerView(name: name.trimmed.isEmpty ? searchTerm : name.trimmed,
                                  platform: platform, target: target) { data in
                    storeImage(data, into: target == .cover ? .cover : .backdrop)
                }
            }
            .sheet(isPresented: $showInstalledApps) {
                InstalledAppsPicker { app in
                    bundleID = app.bundleID
                    if name.trimmed.isEmpty { name = app.name }
                    testMessage = nil
                }
            }
        }
        .presentationSizing(.page)
    }

    // MARK: - Sidebar

    private enum EditorPage: String, CaseIterable, Identifiable {
        case details, opens, art, trailer, music, folders
        var id: String { rawValue }

        var title: String {
            switch self {
            case .art: return "Artwork"
            case .trailer: return "Trailer"
            case .music: return "Music"
            case .details: return "Details"
            case .opens: return "How it opens"
            case .folders: return "Folders"
            }
        }

        var icon: String {
            switch self {
            case .art: return "photo.on.rectangle"
            case .trailer: return "play.rectangle.fill"
            case .music: return "music.note"
            case .details: return "text.alignleft"
            case .opens: return "arrow.right.circle.fill"
            case .folders: return "folder.fill"
            }
        }
    }

    @State private var page: EditorPage?
    /// The orange badge that was tapped, to explain what's needed.
    @State private var warningInfo: EditorPage?

    private var currentPage: EditorPage { page ?? .details }

    private var hasLaunchMethod: Bool {
        !bundleID.trimmed.isEmpty || !urlScheme.trimmed.isEmpty || !shortcutName.trimmed.isEmpty
    }

    private func isDone(_ item: EditorPage) -> Bool {
        switch item {
        case .art: return coverData != nil
        case .trailer: return MediaStore.videoFileURL(named: localVideoName) != nil || !previewVideoURL.isEmpty
        case .music: return MediaStore.themeFileURL(named: localThemeName) != nil || (!themeURL.isEmpty && themeURL != "-")
        case .details: return !name.trimmed.isEmpty
        case .opens: return hasLaunchMethod
        case .folders: return !folderIDs.isEmpty
        }
    }

    private var pageForm: some View {
        Form {
            switch currentPage {
            case .art:
                artworkSection
                screenshotsSection
            case .trailer:
                videoSection
                findTrailerSection
            case .music:
                musicSection
            case .details:
                gameSection
                if showMoreDetails {
                    detailsSection
                } else {
                    Section {
                        Button {
                            withAnimation(.snappy) { showMoreDetails = true }
                        } label: {
                            Label("More details: genre, developer, release date, description", systemImage: "chevron.down.circle")
                        }
                    }
                }
                if game != nil {
                    Section {
                        Button("Delete game", role: .destructive) { confirmDelete = true }
                    }
                }
            case .opens:
                launchSection
            case .folders:
                foldersSection
            }
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                miniPreview
                    .padding(.bottom, 10)
                ForEach(EditorPage.allCases) { item in
                    pageRow(item)
                }
                if game != nil {
                    Divider().padding(.vertical, 10)
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Delete game", systemImage: "trash")
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                }
            }
            .padding(16)
        }
        .background(Color.white.opacity(0.03))
    }

    private func pageRow(_ item: EditorPage) -> some View {
        let selected = currentPage == item
        return Button {
            page = item
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.icon)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .frame(width: 32, height: 32)
                    .background(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.1)),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(item.title)
                    .font(.body.weight(.medium))
                Spacer(minLength: 4)
                if isDone(item) {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.tint)
                } else if needsWarning(item) {
                    // Room for the badge, which sits on top as its own button.
                    Color.clear.frame(width: 26, height: 26)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(selected ? AnyShapeStyle(TintShapeStyle.tint.opacity(0.22)) : AnyShapeStyle(Color.clear),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .overlay(alignment: .trailing) {
            if !isDone(item), needsWarning(item) {
                warningBadge(item)
                    .padding(.trailing, 10)
            }
        }
    }

    private func needsWarning(_ item: EditorPage) -> Bool {
        item == .opens || (item == .details && name.trimmed.isEmpty)
    }

    private func warningMessage(_ item: EditorPage) -> String {
        switch item {
        case .details:
            return "Type the game's name. Pick a match from the list and the artwork and details fill in by themselves."
        default:
            return "Choose how IG Arcade starts the game: pick the installed app, or fill in a URL scheme or a Shortcut name."
        }
    }

    /// Orange badge: tap for a short note on what's needed before you can save.
    private func warningBadge(_ item: EditorPage) -> some View {
        Button {
            warningInfo = item
        } label: {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.body)
                .foregroundStyle(.orange)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Needed to save")
        .accessibilityHint(warningMessage(item))
        .popover(isPresented: Binding(get: { warningInfo == item }, set: { if !$0 { warningInfo = nil } }),
                 arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 10) {
                Label("Needed to save", systemImage: "exclamationmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.orange)
                Text(warningMessage(item))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                if currentPage != item {
                    Button("Go to \(item.title)") {
                        warningInfo = nil
                        page = item
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
            .frame(width: 300)
            .presentationCompactAdaptation(.popover)
        }
    }

    /// Narrow window: the pages become a row of chips above the form.
    private var compactPages: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(EditorPage.allCases) { item in
                    let selected = currentPage == item
                    Button {
                        page = item
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.icon)
                            Text(item.title)
                            if isDone(item) { Image(systemName: "checkmark").font(.caption2.weight(.bold)) }
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .background(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.08)), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 8)
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
    }

    /// Small live card at the top of the sidebar: cover, name and the key details.
    private var miniPreview: some View {
        EditorPreviewCard(name: name.trimmed, platform: platform.trimmed, year: releaseDate.map { $0.formatted(.dateTime.year()) } ?? "",
                          genre: genre.trimmed, coverData: coverData, isFilling: isLoadingInfo || isFindingArt)
    }

    // MARK: - Game

    private var gameSection: some View {
        Section {
            TextField("Name", text: $name)
                .textInputAutocapitalization(.words)
                .font(.title3.weight(.semibold))
                .focused($nameFocused)
                .onAppear {
                    guard game == nil else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { nameFocused = true }
                }
            if showsSuggestions {
                if isSuggesting && suggestions.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Looking for matches…").foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
                ForEach(suggestions.prefix(5)) { candidate in
                    Button {
                        pick(candidate)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: pickedID == candidate.id ? "checkmark.circle.fill" : "sparkle.magnifyingglass")
                                .foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.title).foregroundStyle(.primary)
                                if !candidate.summary.isEmpty {
                                    Text(candidate.summary)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Text("Fill in").font(.caption.weight(.semibold)).foregroundStyle(.tint)
                        }
                    }
                }
            }
            if isLoadingInfo || isFindingArt {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(isLoadingInfo ? "Filling in details…" : "Finding sharp artwork…").foregroundStyle(.secondary)
                }
                .font(.subheadline)
            } else if let infoMessage, !showsSuggestions {
                Label(infoMessage, systemImage: "checkmark.seal.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack {
                TextField("Platform", text: $platform)
                    .textInputAutocapitalization(.words)
                Menu {
                    ForEach(platformSuggestions, id: \.self) { option in
                        Button(option) { platform = option }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                }
                .accessibilityLabel("Choose a platform")
            }
            Toggle(isOn: $isFavorite) {
                Label("Favourite", systemImage: "heart")
            }
        } header: {
            Text(game == nil ? "Type a name and pick a match: the rest fills in." : "Game")
                .textCase(nil)
        }
    }

    // MARK: - Details (for sideloaded games, or to change App Store text)

    private var detailsSection: some View {
        Section {
            TextField("Genre", text: $genre)
                .textInputAutocapitalization(.words)
            TextField("Developer", text: $developer)
                .textInputAutocapitalization(.words)
            TextField("Publisher", text: $publisher)
                .textInputAutocapitalization(.words)
            if let date = releaseDate {
                HStack {
                    DatePicker("Released", selection: Binding(get: { date }, set: { releaseDate = $0 }),
                               displayedComponents: .date)
                    Button {
                        releaseDate = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove release date")
                }
            } else {
                Button {
                    releaseDate = Date()
                } label: {
                    Label("Add release date", systemImage: "calendar.badge.plus")
                }
            }
            TextField("Description", text: $appDescription, axis: .vertical)
                .lineLimit(4...12)
        } header: {
            Text("Details")
        } footer: {
            Text("Filled in automatically. You can change anything here.")
        }
    }

    private var foldersSection: some View {
        Section {
            if folders.isEmpty {
                Text("No folders yet. Make one with + Folder on the home screen.")
                    .foregroundStyle(.secondary)
            }
            if !folders.isEmpty {
                ForEach(folders) { folder in
                    Toggle(isOn: Binding(
                        get: { folderIDs.contains(folder.id) },
                        set: { on in if on { folderIDs.insert(folder.id) } else { folderIDs.remove(folder.id) } }
                    )) {
                        Label(folder.name, systemImage: folder.icon)
                            .foregroundStyle(folder.color)
                    }
                }
            }
        } footer: {
            Text("A game can be in several folders.")
        }
    }

    private var showsSuggestions: Bool {
        name.trimmed.count >= 3 && name.trimmed != pickedName.trimmed && (isSuggesting || !suggestions.isEmpty)
    }

    /// Live matches while typing the name (waits until you pause typing).
    private func suggest(for text: String) async {
        let query = text.trimmed
        guard query.count >= 3, query != pickedName.trimmed else {
            suggestions = []
            isSuggesting = false
            return
        }
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled else { return }
        isSuggesting = true
        let found = (try? await GameInfoService.search(query)) ?? []
        guard !Task.isCancelled else { return }
        suggestions = found
        isSuggesting = false
    }

    private func pick(_ candidate: GameInfoCandidate) {
        pickedID = candidate.id
        name = candidate.title
        pickedName = candidate.title
        suggestions = []
        withAnimation(.snappy) { showMoreDetails = true }
        loadInfo(candidate)
    }

    private func loadInfo(_ candidate: GameInfoCandidate) {
        isLoadingInfo = true
        infoMessage = nil
        Task {
            do {
                let info = try await GameInfoService.info(for: candidate.id)
                wikidataID = info.wikidataID
                if name.trimmed.isEmpty { name = info.title }
                if let date = info.releaseDate { releaseDate = date }
                if !info.genres.isEmpty { genre = info.genres.prefix(2).joined(separator: ", ") }
                if let first = info.developers.first { developer = first }
                if let first = info.publishers.first { publisher = first }
                if let text = info.description, !text.isEmpty { appDescription = text }
                if platform.trimmed.isEmpty, let best = bestPlatform(info.platforms, summary: candidate.summary) {
                    platform = best
                }
                infoMessage = "Filled in: \(info.title)."
            } catch {
                infoMessage = "Couldn't get game info. Check your connection and try again."
            }
            isLoadingInfo = false
            await findArtwork(for: name.trimmed)
        }
    }

    /// The platform the match is known for: the one in its subtitle ("2001 video game for Xbox"),
    /// else the first one IG Arcade knows, else the first listed.
    private func bestPlatform(_ platforms: [String], summary: String) -> String? {
        let text = summary.lowercased()
        let known = Platforms.suggestions.sorted { $0.count > $1.count }
        if let named = known.first(where: { text.contains($0.lowercased()) }) { return named }
        if let listed = platforms.first(where: { name in known.contains { Platforms.key($0) == Platforms.key(name) } }) {
            return listed
        }
        return platforms.first
    }

    /// Sharp cover and background for the picked game, so the preview shows it straight away.
    private func findArtwork(for title: String) async {
        guard !title.isEmpty, coverData == nil || backdropData == nil else { return }
        isFindingArt = true
        let found = await ArtworkFinder.search(name: title, platform: platform, includeAppStore: false)
        let order = ["Xbox", "Steam", "Nintendo", "Retro", "Wikipedia"]
        func urls(_ shapes: [ArtworkCandidate.Shape]) -> [String] {
            found.filter { shapes.contains($0.shape) }
                .sorted { (order.firstIndex(of: $0.source) ?? 9) < (order.firstIndex(of: $1.source) ?? 9) }
                .flatMap { [$0.url] + ($0.fallbackURL.map { [$0] } ?? []) }
        }
        if coverData == nil, let data = await ImageQuality.firstSharp(urls([.tall, .square]), background: false) {
            coverData = ImageProcessor.coverData(from: data, maxDimension: 1200)
        }
        if backdropData == nil, let data = await ImageQuality.firstSharp(urls([.wide]), background: true) {
            backdropData = ImageProcessor.coverData(from: data, maxDimension: 2560)
        }
        isFindingArt = false
    }

    /// Paste an App Store link in the App ID field: the app ID is looked up from the link.
    private func handleAppStoreLink(_ text: String) {
        guard text.contains("apps.apple.com") || text.contains("itunes.apple.com"),
              let range = text.range(of: "/id([0-9]+)", options: .regularExpression),
              let id = Int(text[range].dropFirst(3)) else { return }
        ipaMessage = "Looking up the App Store link…"
        Task {
            if let app = try? await AppStoreSearch.lookup(id: id) {
                bundleID = app.bundleId
                if name.trimmed.isEmpty { name = app.trackName }
                if platform.trimmed.isEmpty { platform = "iOS" }
                ipaMessage = "Found \(app.trackName) on the App Store."
            } else {
                bundleID = ""
                ipaMessage = "Couldn't find that App Store link. Check it and try again."
            }
        }
    }

    // MARK: - Unsaved changes

    /// Everything you can change, to tell whether Cancel would lose something.
    private var snapshot: [String] {
        [name, platform, String(isFavorite), bundleID, urlScheme, shortcutName,
         String(coverData?.count ?? -1), String(backdropData?.count ?? -1), previewVideoURL, localVideoName,
         genre, developer, publisher, appDescription, releaseDate.map { String($0.timeIntervalSince1970) } ?? "",
         folderIDs.sorted().joined(separator: ","), screenshotURLs.joined(separator: ","),
         themeURL, localThemeName, String(themeStart), String(themeEnd), String(themeGain)]
    }

    private var isDirty: Bool {
        guard let initialSnapshot else { return false }
        return snapshot != initialSnapshot
    }

    /// After "Save & add another": a blank form for the next game (folders are kept).
    private func resetForNextGame(after savedName: String) {
        name = ""
        platform = ""
        isFavorite = false
        bundleID = ""
        urlScheme = ""
        shortcutName = ""
        coverData = nil
        backdropData = nil
        previewVideoURL = ""
        localVideoName = ""
        linkedApp = nil
        genre = ""
        developer = ""
        publisher = ""
        appDescription = ""
        releaseDate = nil
        wikidataID = ""
        screenshotURLs = []
        themeURL = ""
        themeTitle = ""
        localThemeName = ""
        themeStart = 0
        themeEnd = 0
        themeGain = 1
        themeCandidates = []
        trailerCandidates = []
        themeMessage = nil
        trailerMessage = nil
        searchTerm = ""
        suggestions = []
        pickedName = ""
        pickedID = nil
        ipaMessage = nil
        videoMessage = nil
        coverItem = nil
        backdropItem = nil
        videoItem = nil
        showMoreDetails = false
        showOtherLaunch = false
        page = nil
        saved = false
        infoMessage = "Saved \(savedName). Now add the next game."
        initialSnapshot = nil
        DispatchQueue.main.async {
            initialSnapshot = snapshot
            nameFocused = true
        }
    }

    // MARK: - Screenshots

    private var screenshotsSection: some View {
        Section {
            if !screenshotURLs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(screenshotURLs, id: \.self) { reference in
                            RemoteImageView(url: reference, height: 90)
                                .overlay(alignment: .topTrailing) {
                                    Button {
                                        removeScreenshot(reference)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.title3)
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, .black.opacity(0.6))
                                    }
                                    .buttonStyle(.plain)
                                    .padding(4)
                                    .accessibilityLabel("Remove screenshot")
                                }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            if isAddingScreenshots {
                HStack {
                    ProgressView()
                    Text("Adding screenshots…")
                }
            } else {
                Button { showScreenshotPhotos = true } label: {
                    Label("Add from Photos", systemImage: "photo.on.rectangle")
                }
                Button { importTarget = .screenshots } label: {
                    Label("Add from Files", systemImage: "folder")
                }
            }
            if !screenshotURLs.isEmpty {
                Button(role: .destructive) {
                    screenshotURLs.forEach { reference in
                        if !(game?.screenshotURLs.contains(reference) ?? false) { MediaStore.deleteScreenshot(reference) }
                    }
                    screenshotURLs = []
                } label: {
                    Label("Remove all screenshots", systemImage: "trash")
                }
            }
        } header: {
            Text("Screenshots")
        } footer: {
            Text("Fetched automatically from Steam or the Xbox Store after saving, if you don't add your own. Shown in the gallery on the game page.")
        }
    }

    private func addScreenshotFiles(_ urls: [URL]) {
        isAddingScreenshots = true
        for url in urls.prefix(10) {
            let accessing = url.startAccessingSecurityScopedResource()
            if let data = try? Data(contentsOf: url), let reference = MediaStore.saveScreenshot(data) {
                screenshotURLs.append(reference)
            }
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        isAddingScreenshots = false
    }

    private func addScreenshots(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        isAddingScreenshots = true
        Task {
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let reference = MediaStore.saveScreenshot(data) {
                    screenshotURLs.append(reference)
                }
            }
            screenshotItems = []
            isAddingScreenshots = false
        }
    }

    /// Unsaved screenshots are deleted right away; saved ones when you tap Save.
    private func removeScreenshot(_ reference: String) {
        screenshotURLs.removeAll { $0 == reference }
        if !(game?.screenshotURLs.contains(reference) ?? false) { MediaStore.deleteScreenshot(reference) }
    }

    // MARK: - Images

    /// Cover and background side by side; each tile is its own menu (Find online, Photos, Files, Remove).
    private var artworkSection: some View {
        Section {
            HStack(alignment: .top, spacing: 16) {
                artworkTile(title: "Cover") {
                    imageMenu(hasImage: coverData != nil,
                              online: { findArtwork = .cover },
                              photos: { showCoverPhotos = true },
                              files: { importTarget = .cover },
                              remove: { coverData = nil }) {
                        imagePreview(coverData, width: 96, height: 128, placeholder: "photo.badge.plus")
                    }
                }
                artworkTile(title: "Background") {
                    imageMenu(hasImage: backdropData != nil,
                              online: { findArtwork = .background },
                              photos: { showBackdropPhotos = true },
                              files: { importTarget = .backdrop },
                              remove: { backdropData = nil }) {
                        imagePreview(backdropData, width: 228, height: 128, placeholder: "photo.on.rectangle.angled")
                    }
                }
                Spacer(minLength: 0)
            }
            .listRowBackground(Color.clear)
        } header: {
            Label {
                Text("Found automatically after saving. Want a specific image? Tap a tile.")
                    .textCase(nil)
            } icon: {
                Image(systemName: "lightbulb.fill").foregroundStyle(.tint)
            }
        } footer: {
            Text("The background is shown behind the carousel and on the game page when there's no trailer. Landscape works best.")
        }
    }

    private func artworkTile<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            content()
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    /// Tap an artwork image to replace or remove it right there.
    private func imageMenu<Content: View>(hasImage: Bool,
                                          online: @escaping () -> Void,
                                          photos: @escaping () -> Void,
                                          files: @escaping () -> Void,
                                          remove: @escaping () -> Void,
                                          @ViewBuilder label: () -> Content) -> some View {
        Menu {
            Button(action: online) { Label("Find online", systemImage: "sparkle.magnifyingglass") }
                .disabled(name.trimmed.isEmpty)
            Button(action: photos) { Label("Choose from Photos", systemImage: "photo.on.rectangle") }
            Button(action: files) { Label("Choose from Files", systemImage: "folder") }
            if hasImage {
                Button(role: .destructive, action: remove) { Label("Remove", systemImage: "trash") }
            }
        } label: {
            label()
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: hasImage ? "pencil.circle.fill" : "plus.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.6))
                        .padding(6)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hasImage ? "Change image" : "Add image")
    }

    private func imagePreview(_ data: Data?, width: CGFloat, height: CGFloat, placeholder: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Group {
            if let data, let image = MediaStore.downsample(data, maxPixel: 600) {
                Color.clear.overlay {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            } else {
                Rectangle()
                    .fill(Theme.placeholder(for: name.trimmed))
                    .overlay {
                        Image(systemName: placeholder)
                            .font(.title)
                            .foregroundStyle(.white.opacity(0.85))
                    }
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.15)) }
        .padding(.vertical, 6)
    }

    private func loadPhoto(_ item: PhotosPickerItem?, into target: ImportTarget) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self) {
                storeImage(data, into: target)
            }
        }
    }

    private func storeImage(_ data: Data, into target: ImportTarget) {
        switch target {
        case .cover:
            if let processed = ImageProcessor.coverData(from: data) { coverData = processed }
        case .backdrop:
            if let processed = ImageProcessor.coverData(from: data, maxDimension: 2560) { backdropData = processed }
        case .video, .ipa, .screenshots, .theme:
            break
        }
    }

    // MARK: - IPA

    private func readIPA(_ url: URL) {
        isReadingIPA = true
        ipaMessage = nil
        Task {
            let result: Result<IPAInfo, Error> = await Task.detached(priority: .userInitiated) {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                return Result { try IPAReader.read(url: url) }
            }.value
            isReadingIPA = false
            switch result {
            case .success(let info):
                let ipaID = info.bundleID.trimmed
                let ipaName = info.name
                let installedID = await Task.detached(priority: .userInitiated) {
                    Self.installedID(matching: ipaID, name: ipaName)
                }.value
                bundleID = installedID ?? ipaID
                if name.trimmed.isEmpty, let appName = info.name { name = appName }
                if platform.trimmed.isEmpty { platform = "iOS" }
                if coverData == nil, let icon = info.icon { coverData = ImageProcessor.coverData(from: icon) }
                if searchTerm.trimmed.isEmpty { searchTerm = info.name ?? "" }
                let version = info.version.map { " \($0)" } ?? ""
                if let installedID, installedID != ipaID {
                    ipaMessage = "Read \(ipaID) from \(info.name ?? url.lastPathComponent)\(version). It's installed as \(installedID), so that ID is used."
                } else {
                    ipaMessage = "Read \(ipaID) from \(info.name ?? url.lastPathComponent)\(version)."
                }
                testMessage = nil
            case .failure(let error):
                ipaMessage = error.localizedDescription
            }
        }
    }

    /// The app ID the IPA's app is installed under. Sideloading apps often change the ID when signing
    /// (com.game.app → com.game.app.ABC123 or ABC123.com.game.app), so the ID inside the IPA may not open anything.
    /// nil = keep the ID from the IPA (it's installed as is, or iOS doesn't tell IG Arcade).
    nonisolated private static func installedID(matching ipaID: String, name: String?) -> String? {
        guard !ipaID.isEmpty else { return nil }
        if Launcher.isInstalled(bundleID: ipaID) == true { return ipaID }
        let apps = Launcher.installedApps()
        guard !apps.isEmpty else { return nil }
        let lower = ipaID.lowercased()
        if let exact = apps.first(where: { $0.bundleID.lowercased() == lower }) { return exact.bundleID }
        let variants = apps.filter {
            let id = $0.bundleID.lowercased()
            return id.hasPrefix(lower + ".") || id.hasSuffix("." + lower)
        }
        if variants.count == 1 { return variants[0].bundleID }
        if let name = name?.trimmed, !name.isEmpty {
            let named = (variants.isEmpty ? apps : variants).filter { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            if named.count == 1 { return named[0].bundleID }
        }
        return nil
    }

    @ViewBuilder
    private var installedStatus: some View {
        let id = bundleID.trimmed
        if !id.isEmpty, Launcher.canCheckInstalled {
            if Launcher.isInstalled(bundleID: id) == true {
                Label("Installed on this iPad", systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.green)
            } else {
                Label("Not found on this iPad. If your sideloading app changed the ID when signing, use the ID it shows.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: - Video

    private var videoSection: some View {
        Section {
            if MediaStore.videoFileURL(named: localVideoName) != nil {
                Label("Your own video is set", systemImage: "film.fill")
                    .foregroundStyle(Theme.accentAlt)
            } else if !previewVideoURL.isEmpty {
                Label("Online trailer: \(trailerSourceName(previewVideoURL))", systemImage: "play.rectangle.fill")
                    .foregroundStyle(Theme.accentAlt)
                Button(role: .destructive) { previewVideoURL = "" } label: {
                    Label("Remove online trailer", systemImage: "xmark.circle")
                }
            } else {
                Label("No video yet", systemImage: "film")
                    .foregroundStyle(.secondary)
            }

            PhotosPicker(selection: $videoItem, matching: .videos) {
                Label("Choose video from Photos", systemImage: "photo.on.rectangle")
            }
            Button { importTarget = .video } label: {
                Label("Choose video from Files", systemImage: "folder")
            }
            if !localVideoName.isEmpty {
                Button(role: .destructive) {
                    removeLocalVideo()
                } label: {
                    Label("Remove your video", systemImage: "trash")
                }
            }
            if let appID = linkedApp?.trackId ?? game?.appStoreID, appID > 0 {
                Button {
                    Task {
                        videoMessage = "Looking for a preview video…"
                        if let video = await AppStoreSearch.previewVideoURL(appID: appID) {
                            previewVideoURL = video
                            videoMessage = "Found the App Store preview video."
                        } else {
                            videoMessage = "This game has no App Store preview video. Add your own instead."
                        }
                    }
                } label: {
                    Label("Find App Store preview video", systemImage: "magnifyingglass")
                }
            }
            if let videoMessage {
                Text(videoMessage).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Preview video")
        } footer: {
            Text("Plays when the game is selected, with sound if Trailer sound is on in Settings. Your own video plays offline and is always used before an online trailer.")
        }
    }

    private func trailerSourceName(_ link: String) -> String {
        if link.hasPrefix("youtube:") { return "YouTube" }
        if link.contains("steamstatic") || link.contains("steampowered") { return "Steam" }
        if link.contains("playstation.net") { return "PlayStation Store" }
        if link.contains("archive.org") { return "Internet Archive" }
        if link.contains("apple.com") || link.contains("mzstatic") { return "App Store" }
        return "Xbox Store"
    }

    /// Every trailer the online sources have, to pick one yourself.
    private var findTrailerSection: some View {
        Section {
            Button {
                Task { await findTrailers() }
            } label: {
                HStack {
                    Label("Find trailers online", systemImage: "sparkle.magnifyingglass")
                    if isFindingTrailers {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(name.trimmed.isEmpty || isFindingTrailers)
            ForEach(trailerCandidates) { candidate in
                Button {
                    previewVideoURL = candidate.reference
                    trailerMessage = "Using the \(candidate.source) trailer."
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: previewVideoURL == candidate.reference ? "checkmark.circle.fill" : (candidate.isYouTube ? "play.rectangle" : "film"))
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(candidate.source).foregroundStyle(.primary)
                            Text(candidate.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(previewVideoURL == candidate.reference ? "In use" : "Use")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tint)
                    }
                }
            }
            HStack {
                TextField("YouTube link", text: $youTubeLink)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button("Use") {
                    if let id = TrailerFinder.youTubeID(from: youTubeLink) {
                        previewVideoURL = "youtube:\(id)"
                        trailerMessage = "Using the YouTube video."
                        youTubeLink = ""
                    } else {
                        trailerMessage = "That isn't a YouTube link. Paste a link like youtube.com/watch?v=… or youtu.be/…"
                    }
                }
                .disabled(youTubeLink.trimmed.isEmpty)
            }
            if let trailerMessage {
                Text(trailerMessage).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Online trailer")
        } footer: {
            Text("Looks on Steam, the PlayStation Store, the Xbox Store, the Internet Archive and YouTube. YouTube trailers play in YouTube's own player, which may show ads, and not as a moving background.")
        }
    }

    private func findTrailers() async {
        isFindingTrailers = true
        trailerMessage = nil
        trailerCandidates = await TrailerFinder.find(name: name.trimmed, platform: platform, wikidataID: wikidataID)
        if trailerCandidates.isEmpty {
            trailerMessage = "No trailers found. Paste a YouTube link, or add your own video above."
        }
        isFindingTrailers = false
    }

    // MARK: - Music

    private var musicSection: some View {
        Group {
            Section {
                if MediaStore.themeFileURL(named: localThemeName) != nil {
                    Label("Your own song is set", systemImage: "music.note")
                        .foregroundStyle(Theme.accentAlt)
                } else if !themeURL.isEmpty, themeURL != "-" {
                    Label(themeTitle.isEmpty ? "Song from a link" : themeTitle, systemImage: "music.note")
                        .foregroundStyle(Theme.accentAlt)
                        .lineLimit(2)
                } else {
                    Label(themeURL == "-" ? "No theme song found online yet" : "No theme song yet", systemImage: "music.note")
                        .foregroundStyle(.secondary)
                }
                if let url = currentThemeURL {
                    Button {
                        if ThemePlayer.shared.isPlaying { ThemePlayer.shared.stop() } else { ThemePlayer.shared.preview(url, part: themePart) }
                    } label: {
                        Label("Listen / stop", systemImage: "playpause.fill")
                    }
                }
                Button { importTarget = .theme } label: {
                    Label("Choose audio file (MP3, M4A)", systemImage: "folder")
                }
                if !localThemeName.isEmpty {
                    Button(role: .destructive) { removeLocalTheme() } label: {
                        Label("Remove your song", systemImage: "trash")
                    }
                }
                if !themeURL.isEmpty, themeURL != "-" {
                    Button(role: .destructive) {
                        themeURL = ""
                        themeTitle = ""
                    } label: {
                        Label("Remove online song", systemImage: "xmark.circle")
                    }
                }
            } header: {
                Text("Theme song")
            } footer: {
                Text("Plays when the game is selected on the home screen, if Play theme songs is on in Settings → Sound & motion. Never at the same time as a trailer. Your own song is used first, also offline.")
            }
            .onChange(of: currentThemeURL) {
                // A different song: start again from its beginning.
                themeStart = 0
                themeEnd = 0
            }

            if currentThemeURL != nil {
                themePartSection
            }

            Section {
                Button {
                    Task { await findThemes() }
                } label: {
                    HStack {
                        Label("Find theme songs online", systemImage: "sparkle.magnifyingglass")
                        if isFindingThemes {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(name.trimmed.isEmpty || isFindingThemes)
                ForEach(themeCandidates) { candidate in
                    themeRow(candidate)
                }
                HStack {
                    TextField("Link to an audio file (.mp3, .m4a)", text: $themeLink)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button("Use") { useThemeLink() }
                        .disabled(themeLink.trimmed.isEmpty)
                }
                if let themeMessage {
                    Text(themeMessage).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Find online")
            } footer: {
                Text("Apple Music and Deezer give free official 30-second previews from the game's soundtrack. For the full song, add your own file, or paste a direct link to an audio file.")
            }
        }
    }

    /// Which part of the song plays, and how loud, for this game.
    private var themePartSection: some View {
        // Online songs are 30-second previews, so the sliders only cover those 30 seconds.
        let length = themeDuration ?? max(30, themeStart, themeEnd)
        return Section {
            if isPreviewSong {
                Label("Apple Music and Deezer only give a 30-second preview, often from the middle of the song, so you choose a part inside those 30 seconds. For any part of the full song, add it as your own MP3 above.",
                      systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Start")
                    Spacer()
                    Text(Self.clock(themeStart)).monospacedDigit().foregroundStyle(.secondary)
                }
                Slider(value: Binding(get: { min(themeStart, length) }, set: { newValue in
                    themeStart = (newValue * 2).rounded() / 2
                    if themeEnd > 0, themeEnd < themeStart + 3 { themeEnd = min(length, themeStart + 3) }
                }), in: 0...length) { editing in
                    if !editing { listenToPart() }
                }
                .accessibilityLabel("Start")
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("End")
                    Spacer()
                    Text(themeEnd == 0 ? "End of song" : Self.clock(themeEnd)).monospacedDigit().foregroundStyle(.secondary)
                }
                Slider(value: Binding(get: { themeEnd == 0 ? length : min(themeEnd, length) }, set: { newValue in
                    let value = (newValue * 2).rounded() / 2
                    themeEnd = value >= length - 0.5 ? 0 : max(value, themeStart + 3)
                }), in: 0...length) { editing in
                    if !editing { listenToPart(nearEnd: true) }
                }
                .accessibilityLabel("End")
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Volume")
                    Spacer()
                    Text("\(Int((themeGain * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                    Slider(value: $themeGain, in: 0.1...1.5, step: 0.05)
                        .accessibilityLabel("Volume")
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                }
            }
            Button { listenToPart() } label: {
                Label("Listen to this part", systemImage: "play.circle")
            }
            if themeStart > 0 || themeEnd > 0 || themeGain != 1 {
                Button { themeStart = 0; themeEnd = 0; themeGain = 1 } label: {
                    Label("Use the whole song at normal volume", systemImage: "arrow.counterclockwise")
                }
            }
        } header: {
            Text("Which part plays")
        } footer: {
            Text("Drag Start and End to pick the part you like; you hear it when you let go. The part loops, fading in and out. Volume is on top of the theme song volume in Settings.")
        }
        .task(id: currentThemeURL?.absoluteString ?? "") { await loadThemeDuration() }
        .onChange(of: themeGain) { ThemePlayer.shared.setGain(themeGain) }
    }

    private static func clock(_ seconds: Double) -> String {
        let whole = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    private var themePart: ThemePlayer.Part {
        ThemePlayer.Part(start: themeStart, end: themeEnd, gain: themeGain)
    }

    /// Plays the chosen part; after moving End, from a few seconds before the end.
    private func listenToPart(nearEnd: Bool = false) {
        guard let url = currentThemeURL else { return }
        let end = themeEnd > 0 ? themeEnd : themeDuration
        let from = nearEnd ? end.map { max(themeStart, $0 - 4) } : nil
        ThemePlayer.shared.preview(url, part: themePart, from: from)
    }

    /// The song is an online 30-second preview (not your own file).
    private var isPreviewSong: Bool {
        MediaStore.themeFileURL(named: localThemeName) == nil && (themeDuration ?? 30) <= 31
    }

    private func loadThemeDuration() async {
        themeDuration = nil
        guard let url = currentThemeURL else { return }
        if let time = try? await AVURLAsset(url: url).load(.duration), time.seconds.isFinite, time.seconds > 0 {
            let duration = time.seconds
            themeDuration = duration
            // A start or end past the song's end (for example 0:55 in a 30-second preview) moves inside it.
            if themeStart > max(0, duration - 3) { themeStart = max(0, ((duration - 10) * 2).rounded() / 2) }
            if themeEnd > duration - 0.5 || (themeEnd > 0 && themeEnd < themeStart + 3) { themeEnd = 0 }
        }
    }

    private func themeRow(_ candidate: ThemeCandidate) -> some View {
        HStack(spacing: 10) {
            Button {
                if let url = URL(string: candidate.url) { ThemePlayer.shared.preview(url) }
            } label: {
                Image(systemName: "play.circle.fill").font(.title2)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .accessibilityLabel("Listen to \(candidate.track)")
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.track).lineLimit(1)
                Text("\(candidate.source) · \(candidate.album)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button(themeURL == candidate.url ? "In use" : "Use") {
                themeURL = candidate.url
                themeTitle = "\(candidate.source): \(candidate.label)"
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.bordered)
        }
    }

    private func useThemeLink() {
        let link = themeLink.trimmed
        if let url = URL(string: link), url.scheme?.hasPrefix("http") == true {
            themeURL = link
            themeTitle = "Link: \(url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent)"
            themeLink = ""
            themeMessage = nil
        } else {
            themeMessage = "Paste a full link that starts with https:// and points to an audio file."
        }
    }

    private var currentThemeURL: URL? {
        if let local = MediaStore.themeFileURL(named: localThemeName) { return local }
        guard !themeURL.isEmpty, themeURL != "-" else { return nil }
        return URL(string: themeURL)
    }

    private func findThemes() async {
        isFindingThemes = true
        themeMessage = nil
        themeCandidates = await ThemeSearch.find(name: name.trimmed)
        if themeCandidates.isEmpty {
            themeMessage = "No soundtrack found on Apple Music or Deezer. Add your own file or paste a link."
        }
        isFindingThemes = false
    }

    private func storeTheme(from url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let newName = try MediaStore.importTheme(from: url)
            if localThemeName != (game?.localThemeName ?? "") { MediaStore.deleteTheme(named: localThemeName) }
            localThemeName = newName
            themeMessage = "Song added: \(url.lastPathComponent)."
        } catch {
            themeMessage = "Couldn't add that file. \(error.localizedDescription)"
        }
    }

    private func removeLocalTheme() {
        ThemePlayer.shared.stop()
        if localThemeName != (game?.localThemeName ?? "") { MediaStore.deleteTheme(named: localThemeName) }
        localThemeName = ""
    }

    private func loadVideo(_ item: PhotosPickerItem?) {
        guard let item else { return }
        videoMessage = "Importing video…"
        Task {
            do {
                if let movie = try await item.loadTransferable(type: PickedMovie.self) {
                    storeVideo(from: movie.url)
                    try? FileManager.default.removeItem(at: movie.url)
                } else {
                    videoMessage = "Couldn't read that video."
                }
            } catch {
                videoMessage = "Couldn't import that video. \(error.localizedDescription)"
            }
        }
    }

    private func storeVideo(from url: URL) {
        do {
            let newName = try MediaStore.importVideo(from: url)
            // Drop an earlier unsaved pick; the saved video is replaced on Save.
            if localVideoName != (game?.localVideoName ?? "") { MediaStore.deleteVideo(named: localVideoName) }
            localVideoName = newName
            videoMessage = "Video added."
        } catch {
            videoMessage = "Couldn't import that video. \(error.localizedDescription)"
        }
    }

    private func removeLocalVideo() {
        if localVideoName != (game?.localVideoName ?? "") { MediaStore.deleteVideo(named: localVideoName) }
        localVideoName = ""
        videoMessage = nil
    }

    /// A video picked but not saved is deleted when the editor closes.
    private func cleanUpUnsavedVideo() {
        guard !saved else { return }
        if localVideoName != (game?.localVideoName ?? "") {
            MediaStore.deleteVideo(named: localVideoName)
        }
        let kept = Set(game?.screenshotURLs ?? [])
        screenshotURLs.filter { !kept.contains($0) }.forEach(MediaStore.deleteScreenshot)
        if localThemeName != (game?.localThemeName ?? "") { MediaStore.deleteTheme(named: localThemeName) }
        ThemePlayer.shared.stop()
    }

    // MARK: - Launch

    private var launchSection: some View {
        Group {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label("App", systemImage: "bolt.fill").font(.subheadline.weight(.semibold))
                    TextField("App ID (com.company.game) or an App Store link", text: $bundleID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                        .onChange(of: bundleID) { _, value in handleAppStoreLink(value) }
                    installedStatus
                }
                Button {
                    importTarget = .ipa
                } label: {
                    if isReadingIPA {
                        HStack {
                            ProgressView()
                            Text("Reading IPA…")
                        }
                    } else {
                        Label("Read from IPA file", systemImage: "doc.zipper")
                    }
                }
                .disabled(isReadingIPA)
                if let ipaMessage {
                    Text(ipaMessage).font(.footnote).foregroundStyle(.secondary)
                }
                if Launcher.installedAppsAvailable {
                    Button {
                        showInstalledApps = true
                    } label: {
                        Label("Choose from installed apps", systemImage: "square.grid.3x3.square")
                    }
                }
            } header: {
                Text("Choose how it opens (app, shortcut or link)")
                    .textCase(nil)
            } footer: {
                Text("For an app: read the ID from the game's IPA file, or paste its App Store link.")
            }

            Section {
                DisclosureGroup(isExpanded: $showOtherLaunch) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("URL scheme", systemImage: "link").font(.subheadline.weight(.semibold))
                        TextField("game://", text: $urlScheme)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.body.monospaced())
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Shortcut name", systemImage: "square.on.square").font(.subheadline.weight(.semibold))
                        HStack {
                            TextField("Name of a shortcut that opens the game", text: $shortcutName)
                                .autocorrectionDisabled()
                            if shortcutName.trimmed.isEmpty && !name.trimmed.isEmpty {
                                Button("Use name") { shortcutName = name.trimmed }
                                    .font(.caption)
                                    .buttonStyle(.bordered)
                            }
                        }
                    }
                    Button {
                        if let url = URL(string: "shortcuts://create-shortcut") { openURL(url) }
                    } label: {
                        Label("Create a shortcut in Shortcuts", systemImage: "square.on.square.badge.plus")
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Shortcut or link")
                        Text("Use these if the game doesn't open as an app.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("IG Arcade tries the app ID first, then the URL scheme, then the Shortcut.")
            }
        }
    }

    /// Numbered steps at the top of a page: what to fill in and what not.
    private func instructionCard(_ steps: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(steps.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: steps[index].0)
                        .foregroundStyle(.tint)
                    Text(steps[index].1)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Save

    private func save(addAnother: Bool = false) {
        ThemePlayer.shared.stop()
        let target: Game
        if let game {
            target = game
        } else {
            target = Game(name: name.trimmed)
            context.insert(target)
        }
        let removed = Set(target.screenshotURLs).subtracting(screenshotURLs)
        removed.forEach(MediaStore.deleteScreenshot)
        if let linkedApp { target.apply(linkedApp) }

        let coverChanged = target.coverData != coverData
        if target.localVideoName != localVideoName {
            MediaStore.deleteVideo(named: target.localVideoName)
        }
        target.name = name.trimmed
        target.platform = platform.trimmed
        target.isFavorite = isFavorite
        target.folderIDs = folders.map(\.id).filter { folderIDs.contains($0) }
        target.bundleID = bundleID.trimmed
        target.urlScheme = urlScheme.trimmed
        target.shortcutName = shortcutName.trimmed
        target.coverData = coverData
        target.backdropData = backdropData
        target.previewVideoURL = previewVideoURL
        target.localVideoName = localVideoName
        target.screenshotURLs = screenshotURLs
        if target.localThemeName != localThemeName { MediaStore.deleteTheme(named: target.localThemeName) }
        target.themeURL = themeURL
        target.themeTitle = themeTitle
        target.localThemeName = localThemeName
        target.themeStart = themeStart
        target.themeEnd = themeEnd
        target.themeGain = themeGain
        target.genre = genre.trimmed
        target.developer = developer.trimmed
        target.appDescription = appDescription.trimmed
        target.publisher = publisher.trimmed
        target.releaseDate = releaseDate
        target.wikidataID = wikidataID
        if linkedApp != nil { target.mediaCheckedAt = .now }
        if coverChanged { GamePalette.invalidate(target) }
        try? context.save()
        saved = true
        if addAnother {
            let savedName = target.name
            Task { await MediaFetcher.refresh(target) }
            resetForNextGame(after: savedName)
        } else {
            dismiss()
        }
    }

    private func deleteGame() {
        guard let game else { return }
        MediaStore.deleteVideo(named: game.localVideoName)
        if localVideoName != game.localVideoName { MediaStore.deleteVideo(named: localVideoName) }
        Set(game.screenshotURLs + screenshotURLs).forEach(MediaStore.deleteScreenshot)
        MediaStore.deleteTheme(named: game.localThemeName)
        if localThemeName != game.localThemeName { MediaStore.deleteTheme(named: localThemeName) }
        context.delete(game)
        try? context.save()
        saved = true
        dismiss()
        onDeleted?()
    }
}

/// Small live card at the top of the Add/Edit sidebar. Its own view with plain inputs,
/// so it redraws on every keystroke in the Name field and as soon as artwork arrives.
private struct EditorPreviewCard: View {
    let name: String
    let platform: String
    let year: String
    let genre: String
    let coverData: Data?
    let isFilling: Bool

    var body: some View {
        let meta = [platform, year, genre].filter { !$0.isEmpty }.joined(separator: " · ")
        let cover = MediaStore.image(data: coverData,
                                     key: "editor-cover-\(coverData?.count ?? 0)-\(coverData?.hashValue ?? 0)",
                                     maxPixel: 300)
        HStack(spacing: 12) {
            Rectangle()
                .fill(Theme.placeholder(for: name))
                .overlay {
                    if let cover {
                        Image(uiImage: cover).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo.badge.plus").foregroundStyle(.white.opacity(0.8))
                    }
                }
                .frame(width: 60, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if !platform.isEmpty {
                        PlatformBadge(platform: platform).scaleEffect(0.8, anchor: .topLeading).padding(4)
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(name.isEmpty ? "New game" : name)
                    .font(.headline)
                    .lineLimit(2)
                    .contentTransition(.opacity)
                Group {
                    if isFilling {
                        Text("Filling in…")
                    } else if meta.isEmpty {
                        Text(name.isEmpty ? "Type a name to start" : "Pick a match to fill in details")
                    } else {
                        Text(meta)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .animation(.snappy, value: coverData?.count)
    }
}
