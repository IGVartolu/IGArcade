import SwiftUI

/// Search Wikipedia/Wikidata for a game and pick the right one.
struct GameInfoSearchView: View {
    let initialQuery: String
    let onPick: (GameInfoCandidate) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [GameInfoCandidate] = []
    @State private var isSearching = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Game name", text: $query)
                            .textInputAutocapitalization(.words)
                            .submitLabel(.search)
                            .onSubmit(runSearch)
                        if isSearching {
                            ProgressView()
                        } else {
                            Button("Search", action: runSearch)
                                .disabled(query.trimmed.isEmpty)
                        }
                    }
                } footer: {
                    if let message { Text(message) }
                }

                Section {
                    ForEach(results) { candidate in
                        Button {
                            onPick(candidate)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.title).font(.body.weight(.semibold))
                                Text(candidate.summary).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Find game info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                if query.isEmpty {
                    query = initialQuery
                    if !query.trimmed.isEmpty { runSearch() }
                }
            }
        }
    }

    private func runSearch() {
        let term = query.trimmed
        guard !term.isEmpty else { return }
        isSearching = true
        message = nil
        Task {
            do {
                results = try await GameInfoService.search(term)
                if results.isEmpty { message = "No games found for \"\(term)\". Try the full English title." }
            } catch {
                message = "Couldn't reach Wikipedia. Check your connection and try again."
            }
            isSearching = false
        }
    }
}
