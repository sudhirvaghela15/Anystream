import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var library: LibraryStore

    private let columns = [
        GridItem(.adaptive(minimum: 130, maximum: 180), spacing: 18),
    ]

    var body: some View {
        ScrollView {
            if library.sortedEntries.isEmpty && library.continueWatching.isEmpty {
                EmptyStateView(
                    title: "Your library is empty",
                    message: "Add titles from a detail page and they show up here. Watch progress is tracked automatically.",
                    systemImage: "books.vertical"
                )
                .padding(.top, 60)
            } else {
                LazyVStack(alignment: .leading, spacing: 28) {
                    if !library.continueWatching.isEmpty {
                        continueSection
                    }
                    if !library.sortedEntries.isEmpty {
                        watchlistSection
                    }
                }
                .padding(.vertical, 18)
            }
        }
        .navigationTitle("Library")
        .navigationDestination(for: MediaItem.self) { item in
            DetailView(item: item)
        }
    }

    private var continueSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Continue Watching")
                .font(.title3.weight(.semibold))
                .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(library.continueWatching) { progress in
                        NavigationLink(value: item(for: progress)) {
                            continueCard(progress)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private func continueCard(_ progress: WatchProgress) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PosterImage(path: progress.posterPath)
                .frame(width: 150, height: 225)
                .overlay(alignment: .bottom) {
                    ProgressView(value: progress.fraction)
                        .progressViewStyle(.linear)
                        .tint(.accentColor)
                        .padding(6)
                }

            Text(progress.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .frame(width: 150, alignment: .leading)

            Text(progress.kind == .movie ? "Resume movie" : "S\(progress.season) · E\(progress.episode)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var watchlistSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Watchlist")
                .font(.title3.weight(.semibold))
                .padding(.horizontal)

            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(library.sortedEntries) { entry in
                    NavigationLink(value: item(for: entry)) {
                        MediaCard(item: item(for: entry), width: 140)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            library.remove(entry: entry)
                        } label: {
                            Label("Remove from Library", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private func item(for entry: LibraryEntry) -> MediaItem {
        .stub(
            id: entry.tmdbID,
            title: entry.title,
            posterPath: entry.posterPath,
            kind: entry.kind
        )
    }

    private func item(for progress: WatchProgress) -> MediaItem {
        .stub(
            id: progress.tmdbID,
            title: progress.title,
            posterPath: progress.posterPath,
            kind: progress.kind
        )
    }
}
