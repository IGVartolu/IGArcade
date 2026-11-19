import SwiftUI
import SwiftData

/// Settings → Library → Folders: rename (tap), reorder (drag) and delete (swipe) your folders.
struct FoldersManagerView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\GameFolder.sortOrder), SortDescriptor(\GameFolder.createdAt)]) private var folders: [GameFolder]
    @Query private var games: [Game]

    @State private var editing: GameFolder?
    @State private var creating = false
    @State private var pendingDelete: GameFolder?

    var body: some View {
        List {
            Section {
                ForEach(folders) { folder in
                    Button {
                        editing = folder
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: folder.icon)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 32, height: 32)
                                .background(.tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            Text(folder.name).foregroundStyle(.primary)
                            Spacer()
                            Text(games.filter { $0.folderIDs.contains(folder.id) }.count.counted("game"))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { pendingDelete = folder }
                    }
                }
                .onMove(perform: move)

                Button {
                    creating = true
                } label: {
                    Label("New folder", systemImage: "plus")
                }
            } footer: {
                Text(folders.isEmpty
                     ? "Folders group games, like \"Halo\" or \"Racing\". A game can be in several folders."
                     : "Tap a folder to rename it or change its games. Drag to reorder (tap Edit), swipe to delete.")
            }
        }
        .navigationTitle("Folders")
        .toolbar {
            if !folders.isEmpty { EditButton() }
        }
        .sheet(item: $editing) { folder in
            FolderEditorView(folder: folder, onDelete: delete)
        }
        .sheet(isPresented: $creating) {
            FolderEditorView(folder: nil, onDelete: delete)
        }
        .confirmationDialog("Delete \(pendingDelete?.name ?? "folder")?",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete folder", role: .destructive) {
                if let folder = pendingDelete { delete(folder) }
                pendingDelete = nil
            }
        } message: {
            Text("The games stay in your library.")
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = folders
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, folder) in ordered.enumerated() { folder.sortOrder = index }
        try? context.save()
    }

    private func delete(_ folder: GameFolder) {
        let id = folder.id
        for game in games where game.folderIDs.contains(id) {
            game.folderIDs.removeAll { $0 == id }
        }
        context.delete(folder)
        try? context.save()
    }
}
