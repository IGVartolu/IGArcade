import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var controller: ControllerManager

    @Query(sort: \Game.createdAt) private var games: [Game]

    @AppStorage("layoutMode") private var layoutRaw = LayoutMode.carousel.rawValue
    @AppStorage("backgroundStyle") private var backgroundRaw = BackgroundStyle.screenshot.rawValue
    @AppStorage("showControllerHints") private var showHints = true
    @AppStorage("directLaunch") private var directLaunch = true

    @State private var exportDocument: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingImport: BackupFile?
    @State private var message: String?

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
                    Toggle("Open games directly", isOn: $directLaunch)
                } header: {
                    Text("Launching")
                } footer: {
                    Text("Opens games by their app ID, without the Shortcuts app appearing. This uses a hidden iOS feature, so it may not work on every iOS version. If it fails, the URL scheme or Shortcut is used.")
                }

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
                    Text("Saves all games, covers, background images, play stats and settings to one file. Your shortcuts themselves stay in the Shortcuts app and sync with iCloud; the backup keeps which shortcut each game uses.")
                }

                Section("Home screen") {
                    Toggle("Show controller hints", isOn: $showHints)
                }

                Section {
                    LabeledContent("Status") {
                        Text(controller.isConnected ? (controller.controllerName ?? "Connected") : "Not connected")
                            .foregroundStyle(controller.isConnected ? Theme.accentAlt : .secondary)
                    }
                } header: {
                    Text("Controller")
                } footer: {
                    Text("D-pad or left stick to move, A to play, B to close, Y to edit, X to add, L/R to switch tabs, Menu for settings.")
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
    }

    private var importTitle: String {
        let count = pendingImport?.games.count ?? 0
        return count == 1 ? "Import 1 game?" : "Import \(count) games?"
    }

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

    private func exportBackup() {
        do {
            exportDocument = BackupDocument(data: try BackupService.export(games: games))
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
