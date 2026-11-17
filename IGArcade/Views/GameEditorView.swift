import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers

/// Add or edit a game: App Store lookup, images, and how it launches.
struct GameEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL

    let game: Game?

    @State private var name: String
    @State private var bundleID: String
    @State private var urlScheme: String
    @State private var shortcutName: String
    @State private var coverData: Data?
    @State private var backdropData: Data?

    @State private var searchTerm = ""
    @State private var results: [AppStoreApp] = []
    @State private var isSearching = false
    @State private var isDownloading = false
    @State private var searchMessage: String?

    @State private var coverItem: PhotosPickerItem?
    @State private var backdropItem: PhotosPickerItem?
    @State private var importTarget: ImageTarget?
    @State private var testMessage: String?
    @State private var confirmDelete = false

    private enum ImageTarget { case cover, backdrop }

    init(game: Game?) {
        self.game = game
        _name = State(initialValue: game?.name ?? "")
        _bundleID = State(initialValue: game?.bundleID ?? "")
        _urlScheme = State(initialValue: game?.urlScheme ?? "")
        _shortcutName = State(initialValue: game?.shortcutName ?? "")
        _coverData = State(initialValue: game?.coverData)
        _backdropData = State(initialValue: game?.backdropData)
        _searchTerm = State(initialValue: game?.name ?? "")
    }

    private var canSave: Bool {
        !name.trimmed.isEmpty && (!bundleID.trimmed.isEmpty || !urlScheme.trimmed.isEmpty || !shortcutName.trimmed.isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                appStoreSection
                Section("Game") {
                    TextField("Name", text: $name)
                        .textInputAutocapitalization(.words)
                }
                coverSection
                backdropSection
                launchSection
                if game != nil {
                    Section {
                        Button("Delete game", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(game == nil ? "Add Game" : "Edit Game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                }
            }
            .onChange(of: coverItem) { _, item in loadPhoto(item, into: .cover) }
            .onChange(of: backdropItem) { _, item in loadPhoto(item, into: .backdrop) }
            .fileImporter(isPresented: Binding(get: { importTarget != nil }, set: { if !$0 { importTarget = nil } }),
                          allowedContentTypes: [.image]) { result in
                let target = importTarget
                guard case .success(let url) = result, let target else { return }
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) { store(data, into: target) }
            }
            .confirmationDialog("Delete \(name.trimmed.isEmpty ? "this game" : name.trimmed)?",
                                isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) { deleteGame() }
            } message: {
                Text("The shortcut in the Shortcuts app is not deleted.")
            }
        }
    }

    // MARK: - App Store

    private var appStoreSection: some View {
        Section {
            HStack {
                TextField("Game name", text: $searchTerm)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.search)
                    .onSubmit(runSearch)
                if isSearching {
                    ProgressView()
                } else {
                    Button("Search", action: runSearch)
                        .disabled(searchTerm.trimmed.isEmpty)
                }
            }
            ForEach(results) { app in
                Button {
                    apply(app)
                } label: {
                    HStack(spacing: 12) {
                        AsyncImage(url: URL(string: app.artworkUrl100 ?? "")) { image in
                            image.resizable()
                        } placeholder: {
                            Color.gray.opacity(0.3)
                        }
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.trackName).font(.body.weight(.semibold)).lineLimit(1)
                            Text(app.sellerName ?? app.bundleId).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if app.bundleId == bundleID.trimmed {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accentAlt)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            if isDownloading {
                HStack {
                    ProgressView()
                    Text("Downloading cover and screenshot")
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Find on the App Store")
        } footer: {
            Text(searchMessage ?? "Fills in the app ID, cover and background image. Only the name you type is sent to Apple.")
        }
    }

    private func runSearch() {
        let term = searchTerm.trimmed
        guard !term.isEmpty else { return }
        isSearching = true
        searchMessage = nil
        Task {
            do {
                let found = try await AppStoreSearch.search(term)
                results = found
                if found.isEmpty { searchMessage = "No apps found for \"\(term)\"." }
            } catch {
                searchMessage = "Couldn't reach the App Store. Check your connection and try again."
            }
            isSearching = false
        }
    }

    private func apply(_ app: AppStoreApp) {
        bundleID = app.bundleId
        if name.trimmed.isEmpty { name = app.trackName }
        results = []
        searchMessage = "Linked to \(app.trackName) (\(app.bundleId))."
        let needsCover = coverData == nil
        let needsBackdrop = backdropData == nil
        guard needsCover || needsBackdrop else { return }
        isDownloading = true
        Task {
            if needsCover, let data = await AppStoreSearch.download(app.artworkUrl512) {
                coverData = ImageProcessor.coverData(from: data)
            }
            if needsBackdrop, let data = await AppStoreSearch.download(app.bestScreenshot) {
                backdropData = ImageProcessor.coverData(from: data, maxDimension: 1600)
            }
            isDownloading = false
        }
    }

    // MARK: - Images

    private var coverSection: some View {
        Section("Cover") {
            HStack {
                Spacer()
                imagePreview(coverData, width: 120, height: 160, placeholder: "photo.badge.plus")
                Spacer()
            }
            .listRowBackground(Color.clear)
            PhotosPicker(selection: $coverItem, matching: .images) {
                Label("Choose from Photos", systemImage: "photo.on.rectangle")
            }
            Button { importTarget = .cover } label: {
                Label("Choose from Files", systemImage: "folder")
            }
            if coverData != nil {
                Button(role: .destructive) { coverData = nil } label: {
                    Label("Remove cover", systemImage: "trash")
                }
            }
        }
    }

    private var backdropSection: some View {
        Section {
            HStack {
                Spacer()
                imagePreview(backdropData, width: 240, height: 135, placeholder: "photo.on.rectangle.angled")
                Spacer()
            }
            .listRowBackground(Color.clear)
            PhotosPicker(selection: $backdropItem, matching: .images) {
                Label("Choose from Photos", systemImage: "photo.on.rectangle")
            }
            Button { importTarget = .backdrop } label: {
                Label("Choose from Files", systemImage: "folder")
            }
            if backdropData != nil {
                Button(role: .destructive) { backdropData = nil } label: {
                    Label("Remove background image", systemImage: "trash")
                }
            }
        } header: {
            Text("Background image")
        } footer: {
            Text("Used by the Game screenshot background. A landscape screenshot from the game looks best.")
        }
    }

    private func imagePreview(_ data: Data?, width: CGFloat, height: CGFloat, placeholder: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Group {
            if let data, let image = UIImage(data: data) {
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

    private func loadPhoto(_ item: PhotosPickerItem?, into target: ImageTarget) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self) {
                store(data, into: target)
            }
        }
    }

    private func store(_ data: Data, into target: ImageTarget) {
        switch target {
        case .cover:
            if let processed = ImageProcessor.coverData(from: data) { coverData = processed }
        case .backdrop:
            if let processed = ImageProcessor.coverData(from: data, maxDimension: 1600) { backdropData = processed }
        }
    }

    // MARK: - Launch

    private var launchSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Label("App ID", systemImage: "bolt.fill").font(.subheadline.weight(.semibold))
                TextField("com.mojang.minecraftpe", text: $bundleID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
            }
            Button {
                let ok = Launcher.openApp(bundleID: bundleID.trimmed)
                testMessage = ok ? nil : "iOS didn't open \(bundleID.trimmed). Check the app ID, or use a URL scheme or Shortcut instead."
            } label: {
                Label("Test app ID", systemImage: "play.circle")
            }
            .disabled(bundleID.trimmed.isEmpty)

            VStack(alignment: .leading, spacing: 6) {
                Label("URL scheme", systemImage: "link").font(.subheadline.weight(.semibold))
                TextField("minecraft://", text: $urlScheme)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
            }
            Button {
                guard let url = Game.schemeURL(for: urlScheme) else { return }
                openURL(url) { accepted in
                    testMessage = accepted ? nil : "No installed app handles \(url.absoluteString)."
                }
            } label: {
                Label("Test URL scheme", systemImage: "play.circle")
            }
            .disabled(Game.schemeURL(for: urlScheme) == nil)

            VStack(alignment: .leading, spacing: 6) {
                Label("Shortcut name", systemImage: "square.on.square").font(.subheadline.weight(.semibold))
                HStack {
                    TextField("Optional", text: $shortcutName)
                        .autocorrectionDisabled()
                    if shortcutName.trimmed.isEmpty && !name.trimmed.isEmpty {
                        Button("Use name") { shortcutName = name.trimmed }
                            .font(.caption)
                            .buttonStyle(.bordered)
                    }
                }
            }
            Button {
                if let url = Game.shortcutURL(for: shortcutName) { openURL(url) }
            } label: {
                Label("Test shortcut", systemImage: "play.circle")
            }
            .disabled(shortcutName.trimmed.isEmpty)
            Button {
                if let url = URL(string: "shortcuts://create-shortcut") { openURL(url) }
            } label: {
                Label("Create a shortcut in Shortcuts", systemImage: "square.on.square.badge.plus")
            }

            if let testMessage {
                Text(testMessage)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("How to open the game")
        } footer: {
            Text("IG Arcade tries the app ID first, which opens the game directly without the Shortcuts app. If that fails it uses the URL scheme, then the Shortcut. Fill in at least one.")
        }
    }

    // MARK: - Save

    private func save() {
        let target: Game
        if let game {
            target = game
        } else {
            target = Game(name: name.trimmed)
            context.insert(target)
        }
        let coverChanged = target.coverData != coverData
        target.name = name.trimmed
        target.bundleID = bundleID.trimmed
        target.urlScheme = urlScheme.trimmed
        target.shortcutName = shortcutName.trimmed
        target.coverData = coverData
        target.backdropData = backdropData
        if coverChanged { GamePalette.invalidate(target) }
        try? context.save()
        dismiss()
    }

    private func deleteGame() {
        guard let game else { return }
        context.delete(game)
        try? context.save()
        dismiss()
    }
}
