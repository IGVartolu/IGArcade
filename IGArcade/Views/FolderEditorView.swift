import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers

/// Create or edit a folder: name, icon, colour, and which games are in it.
struct FolderEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: Game.librarySort) private var games: [Game]

    let folder: GameFolder?
    let onDelete: ((GameFolder) -> Void)?

    @State private var name: String
    @State private var icon: String
    @State private var colorHex: String
    @State private var members: Set<UUID>
    @State private var search = ""
    @State private var confirmDelete = false
    @State private var effectRaw: String
    @State private var effectInFolderColor: Bool

    init(folder: GameFolder?, preselected: Game? = nil, onDelete: ((GameFolder) -> Void)? = nil) {
        self.folder = folder
        self.onDelete = onDelete
        _name = State(initialValue: folder?.name ?? "")
        _icon = State(initialValue: folder?.icon ?? "folder.fill")
        _colorHex = State(initialValue: folder?.colorHex ?? FolderStyle.colors[0])
        _members = State(initialValue: preselected.map { [$0.uuid] } ?? [])
        _effectRaw = State(initialValue: folder?.effectRaw ?? "")
        _effectInFolderColor = State(initialValue: folder?.effectInFolderColor ?? false)
    }

    private var filteredGames: [Game] {
        let query = search.trimmed
        guard !query.isEmpty else { return games }
        return games.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.platform.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: icon)
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(Color(hex: colorHex) ?? Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        TextField("Folder name", text: $name)
                            .font(.title3.weight(.semibold))
                            .textInputAutocapitalization(.words)
                    }
                    .padding(.vertical, 4)
                }

                Section("Colour") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 12)], spacing: 12) {
                        ForEach(FolderStyle.colors, id: \.self) { hex in
                            Button {
                                colorHex = hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: hex) ?? .gray)
                                    .frame(width: 34, height: 34)
                                    .overlay {
                                        if hex == colorHex {
                                            Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Colour \(hex)")
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Picker("Background effect", selection: $effectRaw) {
                        Text("Same as Settings").tag("")
                        Text("Off").tag("none")
                        ForEach(EffectStyle.allCases) { style in
                            Text(style.title).tag(style.rawValue)
                        }
                    }
                    Toggle("Effect in folder colour", isOn: $effectInFolderColor)
                        .disabled(effectRaw == "none")
                } header: {
                    Text("Theme")
                } footer: {
                    Text("Used on the home screen while this folder is selected in the filter bar.")
                }

                Section("Icon") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 10)], spacing: 10) {
                        ForEach(FolderStyle.icons, id: \.self) { symbol in
                            Button {
                                icon = symbol
                            } label: {
                                Image(systemName: symbol)
                                    .font(.title3)
                                    .frame(width: 44, height: 44)
                                    .foregroundStyle(symbol == icon ? Color.white : Color.primary)
                                    .background(symbol == icon ? (Color(hex: colorHex) ?? Theme.accent) : Color.white.opacity(0.06),
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    TextField("Search games", text: $search)
                        .textInputAutocapitalization(.never)
                    ForEach(filteredGames) { game in
                        Button {
                            if members.contains(game.uuid) { members.remove(game.uuid) } else { members.insert(game.uuid) }
                        } label: {
                            HStack(spacing: 12) {
                                CoverTile(game: game, isSelected: false, cornerRadius: 6)
                                    .frame(width: 34, height: 45)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(game.name).font(.body.weight(.semibold)).lineLimit(1)
                                    if !game.platform.isEmpty {
                                        Text(game.platform).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: members.contains(game.uuid) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(members.contains(game.uuid) ? Theme.accentAlt : .secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Games in this folder (\(members.count))")
                }

                if folder != nil {
                    Section {
                        Button("Delete folder", role: .destructive) { confirmDelete = true }
                    } footer: {
                        Text("The games stay in your library.")
                    }
                }
            }
            .navigationTitle(folder == nil ? "New Folder" : "Edit Folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmed.isEmpty)
                }
            }
            .confirmationDialog("Delete \(name.trimmed.isEmpty ? "this folder" : name.trimmed)?",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete folder", role: .destructive) {
                    if let folder { onDelete?(folder) }
                    dismiss()
                }
            } message: {
                Text("The games stay in your library.")
            }
            .onAppear {
                // Existing folder: tick the games already in it.
                if let folder {
                    members.formUnion(games.filter { $0.folderIDs.contains(folder.id) }.map(\.uuid))
                }
            }
        }
    }

    private func save() {
        let target: GameFolder
        if let folder {
            target = folder
        } else {
            target = GameFolder(name: name.trimmed)
            context.insert(target)
        }
        target.name = name.trimmed
        target.icon = icon
        target.colorHex = colorHex
        target.effectRaw = effectRaw
        target.effectInFolderColor = effectInFolderColor
        for game in games {
            let inFolder = game.folderIDs.contains(target.id)
            if members.contains(game.uuid), !inFolder {
                game.folderIDs.append(target.id)
            } else if !members.contains(game.uuid), inFolder {
                game.folderIDs.removeAll { $0 == target.id }
            }
        }
        try? context.save()
        dismiss()
    }
}

/// Settings page: choose your own logo image for each platform in your library.
struct PlatformLogosView: View {
    @Environment(\.modelContext) private var context
    @Query private var logos: [PlatformLogo]
    let platforms: [String]

    @State private var editingPlatform: String?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPicker = false
    @State private var importError: String?

    var body: some View {
        List {
            Section {
                if platforms.isEmpty {
                    Text("Set a platform on your games first (Edit → Platform).")
                        .foregroundStyle(.secondary)
                }
                ForEach(platforms, id: \.self) { platform in
                    HStack(spacing: 12) {
                        PlatformBadge(platform: platform, large: true)
                        Text(platform)
                        Spacer()
                        Menu {
                            Button("Choose from Photos", systemImage: "photo") {
                                editingPlatform = platform
                                showPicker = true
                            }
                            Button("Choose from Files", systemImage: "folder") {
                                pickLogoFile(for: platform)
                            }
                            if logo(for: platform) != nil {
                                Button("Use built-in badge", systemImage: "arrow.uturn.backward", role: .destructive) {
                                    removeLogo(for: platform)
                                }
                            }
                        } label: {
                            Text(logo(for: platform) == nil ? "Add logo" : "Change")
                        }
                    }
                }
            } footer: {
                Text("A logo with a transparent background looks best. It replaces the coloured badge on covers and in the filter bar.")
            }
        }
        .navigationTitle("Platform logos")
        .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, item in
            guard let item, let platform = editingPlatform else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { store(data, for: platform) }
                pickerItem = nil
            }
        }
        .alert("Couldn't use that file", isPresented: Binding(get: { importError != nil },
                                                             set: { if !$0 { importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }

    private func pickLogoFile(for platform: String) {
        FilePicker.open([.image]) { result in
            do {
                let urls = try result.get()
                defer { FilePicker.discard(urls) }
                if let url = urls.first { store(try Data(contentsOf: url), for: platform) }
            } catch {
                importError = error.localizedDescription
            }
        }
    }

    private func logo(for platform: String) -> PlatformLogo? {
        logos.first { $0.key == Platforms.key(platform) }
    }

    private func store(_ data: Data, for platform: String) {
        guard let png = ImageProcessor.logoData(from: data) else { return }
        if let existing = logo(for: platform) {
            existing.imageData = png
        } else {
            context.insert(PlatformLogo(key: Platforms.key(platform), imageData: png))
        }
        try? context.save()
    }

    private func removeLogo(for platform: String) {
        if let existing = logo(for: platform) {
            context.delete(existing)
            try? context.save()
        }
    }
}

