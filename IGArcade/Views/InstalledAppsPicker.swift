import SwiftUI

/// Lists apps installed on this device (App Store and sideloaded) so you can pick a game's app ID.
struct InstalledAppsPicker: View {
    let onPick: (InstalledApp) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var apps: [InstalledApp] = []
    @State private var loaded = false
    @State private var search = ""

    private var filtered: [InstalledApp] {
        let query = search.trimmed
        guard !query.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.bundleID.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if !loaded {
                    ProgressView("Looking for installed apps")
                } else if apps.isEmpty {
                    ContentUnavailableView {
                        Label("iOS didn't share the app list", systemImage: "lock.shield")
                    } description: {
                        Text("Type the game's app ID yourself instead. Sideloading apps usually show it in the app's details, for example in FlareStore.")
                    }
                } else {
                    List(filtered) { app in
                        Button {
                            onPick(app)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name).font(.body.weight(.semibold))
                                Text(app.bundleID).font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .searchable(text: $search, prompt: "Search apps")
                }
            }
            .navigationTitle("Installed apps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task {
                apps = Launcher.installedApps()
                loaded = true
            }
        }
    }
}
