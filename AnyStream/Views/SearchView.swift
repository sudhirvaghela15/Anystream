import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var app: AppState

    @State private var query = ""
    @State private var results: [MediaItem] = []
    @State private var isSearching = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.adaptive(minimum: 130, maximum: 180), spacing: 18),
    ]

    var body: some View {
        ScrollView {
            if let errorMessage {
                LoadingErrorView(message: errorMessage)
            } else if isSearching && results.isEmpty {
                ProgressView("Searching TMDB…")
                    .frame(maxWidth: .infinity)
                    .padding(60)
            } else if results.isEmpty {
                EmptyStateView(
                    title: query.isEmpty ? "Find something to watch" : "No matches",
                    message: query.isEmpty
                        ? "Search movies, series and anime by title."
                        : "TMDB returned no titles for “\(query)”.",
                    systemImage: "magnifyingglass"
                )
            } else {
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(results) { item in
                        NavigationLink(value: item) {
                            MediaCard(item: item, width: 140)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Search")
        .modifier(AlwaysVisibleSearchBar(query: $query))
        .navigationDestination(for: MediaItem.self) { item in
            DetailView(item: item)
        }
        .task(id: query) {
            await search()
        }
    }

    private func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            results = []
            errorMessage = nil
            isSearching = false
            return
        }
        guard let client = app.client else {
            errorMessage = "Add your TMDB token in Settings first."
            return
        }

        isSearching = true
        errorMessage = nil

        // Debounce: a new keystroke cancels this task before the request.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        guard trimmed == query.trimmingCharacters(in: .whitespacesAndNewlines) else { return }

        do {
            let items = try await client.search(query: trimmed)
            guard !Task.isCancelled else { return }
            results = items
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }

        isSearching = false
    }
}

/// Native `.searchable`, but pinned below the navigation bar on iOS.
/// Default (`.automatic`) placement hides the search field under the large
/// title on iPhone until the content is pulled down.
private struct AlwaysVisibleSearchBar: ViewModifier {
    @Binding var query: String

    func body(content: Content) -> some View {
        #if os(iOS)
        content.searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Movies, shows, anime"
        )
        #else
        content.searchable(text: $query, prompt: "Movies, shows, anime")
        #endif
    }
}
