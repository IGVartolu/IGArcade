import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers

/// Add or edit a game: name, the Shortcut that opens it, and a cover image.
struct GameEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL

    let game: Game?

    @State private var name: String
    @State private var shortcutName: String
    @State private var sameName: Bool
    @State private var coverData: Data?
    @State private var photoItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var confirmDelete = false

    init(game: Game?) {
        self.game = game
        let existingShortcut = game?.shortcutName ?? ""
        _name = State(initialValue: game?.name ?? "")
        _shortcutName = State(initialValue: existingShortcut)
        _sameName = State(initialValue: game == nil || existingShortcut == game?.name)
        _coverData = State(initialValue: game?.coverData)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var effectiveShortcut: String {
        sameName ? trimmedName : shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var canSave: Bool { !trimmedName.isEmpty && !effectiveShortcut.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section("Cover") {
                    HStack {
                        Spacer()
                        coverPreview
                        Spacer()
                    }
                    .listRowBackground(Color.clear)

                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Choose from Photos", systemImage: "photo.on.rectangle")
                    }
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Choose from Files", systemImage: "folder")
                    }
                    if coverData != nil {
                        Button(role: .destructive) {
                            coverData = nil
                        } label: {
                            Label("Remove cover", systemImage: "trash")
                        }
                    }
                }

                Section("Game") {
                    TextField("Name", text: $name)
                        .textInputAutocapitalization(.words)
                    Toggle("Shortcut has the same name", isOn: $sameName)
                    if !sameName {
                        TextField("Shortcut name", text: $shortcutName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }

                Section {
                    Button {
                        if let url = URL(string: "shortcuts://create-shortcut") { openURL(url) }
                    } label: {
                        Label("Create the shortcut in Shortcuts", systemImage: "square.on.square.badge.plus")
                    }
                    Button {
                        if let url = Game.shortcutURL(for: effectiveShortcut) { openURL(url) }
                    } label: {
                        Label("Test shortcut", systemImage: "play.circle")
                    }
                    .disabled(effectiveShortcut.isEmpty)
                } header: {
                    Text("Shortcut")
                } footer: {
                    ShortcutHowTo().padding(.top, 4)
                }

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
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let processed = ImageProcessor.coverData(from: data) {
                        coverData = processed
                    }
                }
            }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.image]) { result in
                guard case .success(let url) = result else { return }
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url),
                   let processed = ImageProcessor.coverData(from: data) {
                    coverData = processed
                }
            }
            .confirmationDialog("Delete \(trimmedName.isEmpty ? "this game" : trimmedName)?",
                                isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) { deleteGame() }
            } message: {
                Text("The shortcut in the Shortcuts app is not deleted.")
            }
        }
    }

    @ViewBuilder
    private var coverPreview: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Group {
            if let coverData, let image = UIImage(data: coverData) {
                Color.clear.overlay {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            } else {
                Rectangle()
                    .fill(Theme.placeholder(for: trimmedName))
                    .overlay {
                        Image(systemName: "photo.badge.plus")
                            .font(.largeTitle)
                            .foregroundStyle(.white.opacity(0.85))
                    }
            }
        }
        .frame(width: 140, height: 187)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.15)) }
        .padding(.vertical, 6)
    }

    private func save() {
        if let game {
            game.name = trimmedName
            game.shortcutName = effectiveShortcut
            game.coverData = coverData
        } else {
            context.insert(Game(name: trimmedName, shortcutName: effectiveShortcut, coverData: coverData))
        }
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
