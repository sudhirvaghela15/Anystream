import Foundation

// MARK: - Persisted models

struct LibraryEntry: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var posterPath: String?
    var kind: MediaKind
    var addedAt: Date

    static func key(kind: MediaKind, id: Int) -> String {
        "\(kind.rawValue):\(id)"
    }
}

struct WatchProgress: Codable, Identifiable, Hashable {
    var id: String
    var mediaKey: String
    var title: String
    var posterPath: String?
    var kind: MediaKind
    var season: Int
    var episode: Int
    var seconds: Double
    var duration: Double
    var updatedAt: Date

    var fraction: Double {
        guard duration > 1 else { return 0 }
        return min(max(seconds / duration, 0), 1)
    }
}

// MARK: - Store

/// Watchlist + continue-watching, persisted as JSON in Application Support.
/// Personal-use app, so a small file is plenty (no database needed).
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var entries: [LibraryEntry] = []
    @Published private(set) var progress: [String: WatchProgress] = [:]

    private let directory: URL
    private let libraryURL: URL
    private let progressURL: URL

    init() {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        directory = base.appendingPathComponent("AnyStream", isDirectory: true)
        libraryURL = directory.appendingPathComponent("library.json")
        progressURL = directory.appendingPathComponent("progress.json")

        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        load()
    }

    // MARK: Watchlist

    func isInLibrary(kind: MediaKind, id: Int) -> Bool {
        entries.contains { $0.id == LibraryEntry.key(kind: kind, id: id) }
    }

    func toggle(kind: MediaKind, id: Int, title: String, posterPath: String?) {
        let key = LibraryEntry.key(kind: kind, id: id)
        if let index = entries.firstIndex(where: { $0.id == key }) {
            entries.remove(at: index)
        } else {
            entries.insert(
                LibraryEntry(
                    id: key,
                    title: title,
                    posterPath: posterPath,
                    kind: kind,
                    addedAt: Date()
                ),
                at: 0
            )
        }
        saveLibrary()
    }

    func remove(entry: LibraryEntry) {
        entries.removeAll { $0.id == entry.id }
        saveLibrary()
    }

    var sortedEntries: [LibraryEntry] {
        entries.sorted { $0.addedAt > $1.addedAt }
    }

    // MARK: Progress

    func progress(for kind: MediaKind, id: Int, season: Int, episode: Int) -> WatchProgress? {
        let key = progressKey(kind: kind, id: id, season: season, episode: episode)
        return progress[key]
    }

    func record(
        kind: MediaKind,
        id: Int,
        title: String,
        posterPath: String?,
        season: Int,
        episode: Int,
        seconds: Double,
        duration: Double
    ) {
        guard seconds.isFinite, seconds >= 0 else { return }
        guard duration > 30 || seconds > 5 else { return }

        let key = progressKey(kind: kind, id: id, season: season, episode: episode)
        progress[key] = WatchProgress(
            id: key,
            mediaKey: LibraryEntry.key(kind: kind, id: id),
            title: title,
            posterPath: posterPath,
            kind: kind,
            season: season,
            episode: episode,
            seconds: seconds,
            duration: max(duration, seconds),
            updatedAt: Date()
        )
        saveProgress()
    }

    /// In-progress titles, most recent first. Finished items fall off.
    var continueWatching: [WatchProgress] {
        progress.values
            .filter { $0.fraction > 0.01 && $0.fraction < 0.95 }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Latest progress for a show/movie, used to preselect the next episode.
    func latest(for kind: MediaKind, id: Int) -> WatchProgress? {
        let mediaKey = LibraryEntry.key(kind: kind, id: id)
        return progress.values
            .filter { $0.mediaKey == mediaKey }
            .max { $0.updatedAt < $1.updatedAt }
    }

    func clearProgress() {
        progress.removeAll()
        saveProgress()
    }

    private func progressKey(kind: MediaKind, id: Int, season: Int, episode: Int) -> String {
        kind == .movie
            ? LibraryEntry.key(kind: kind, id: id)
            : "\(LibraryEntry.key(kind: kind, id: id)):s\(season)e\(episode)"
    }

    // MARK: Persistence

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: libraryURL),
           let decoded = try? decoder.decode([LibraryEntry].self, from: data) {
            entries = decoded
        }
        if let data = try? Data(contentsOf: progressURL),
           let decoded = try? decoder.decode([String: WatchProgress].self, from: data) {
            progress = decoded
        }
    }

    private func saveLibrary() {
        save(entries, to: libraryURL)
    }

    private func saveProgress() {
        save(progress, to: progressURL)
    }

    private func save<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

// MARK: - Helpers for navigation stubs

extension LibraryEntry {
    var tmdbID: Int {
        Int(id.components(separatedBy: ":").last ?? "") ?? 0
    }
}

extension WatchProgress {
    var tmdbID: Int {
        Int(mediaKey.components(separatedBy: ":").last ?? "") ?? 0
    }
}

extension MediaItem {
    /// Lightweight item used to open the detail screen from library entries,
    /// where only the title/poster were stored.
    static func stub(
        id: Int,
        title: String,
        posterPath: String?,
        kind: MediaKind
    ) -> MediaItem {
        MediaItem(
            id: id,
            mediaType: kind.rawValue,
            title: kind == .movie ? title : nil,
            name: kind == .tv ? title : nil,
            originalTitle: nil,
            originalName: nil,
            overview: nil,
            posterPath: posterPath,
            backdropPath: nil,
            voteAverage: nil,
            releaseDate: nil,
            firstAirDate: nil,
            genreIDs: nil,
            originalLanguage: nil,
            originCountry: nil
        )
    }
}
