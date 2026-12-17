import Foundation

/// Shared app state: TMDB client, home feed and app-level alerts.
@MainActor
final class AppState: ObservableObject {
    let settings: AppSettings
    let library: LibraryStore

    @Published private(set) var client: TMDBClient?
    @Published private(set) var identifiers: IdentifierResolver?

    @Published var homeMovies: [MediaItem] = []
    @Published var homeTV: [MediaItem] = []
    @Published var isLoadingHome = false
    @Published var homeError: String?

    @Published var alertMessage: String?

    /// True while the macOS player is pushed onto the active tab's stack.
    /// Used to hide the tab picker in the window toolbar.
    @Published var isPlayerActive = false

    private let animeClient = AniListClient()

    init(settings: AppSettings? = nil, library: LibraryStore? = nil) {
        self.settings = settings ?? AppSettings()
        self.library = library ?? LibraryStore()
        configure()
    }

    /// Rebuild the TMDB client after the token changes.
    func configure() {
        guard settings.isConfigured else {
            client = nil
            identifiers = nil
            return
        }
        let client = TMDBClient(token: settings.trimmedToken)
        self.client = client
        identifiers = IdentifierResolver(tmdb: client)
    }

    func bootstrap() async {
        configure()

        // Compile the adblock list in the background so the first embed open is fast.
        _ = await AdBlocker.shared.contentRuleList()

        if client != nil {
            await refreshHome()
        }
    }

    // MARK: - Home

    func refreshHome() async {
        guard let client else { return }
        isLoadingHome = true
        homeError = nil
        defer { isLoadingHome = false }

        do {
            async let movies = client.trending(kind: .movie)
            async let tv = client.trending(kind: .tv)
            let (movieItems, tvItems) = try await (movies, tv)
            homeMovies = movieItems
            homeTV = tvItems
        } catch {
            homeError = error.localizedDescription
        }
    }

    // MARK: - Playback

    /// Resolves any alternate IDs the chosen source needs, then returns a
    /// request the player can present. Returns nil (and sets `alertMessage`)
    /// when the title cannot be played by that source.
    func preparePlayback(
        detail: MediaDetail,
        kind: MediaKind,
        season: Int,
        episode: Int,
        source: PlayerSource,
        dub: Bool,
        startTime: Double
    ) async -> PlaybackRequest? {
        let isAnime = detail.isAnime(kind: kind)
        var imdbID: String?
        var kinopoiskID: String?
        var anilistID: Int?
        var animeTitle: String?

        if let identifiers {
            if source.needsIMDbID {
                imdbID = try? await identifiers.imdbID(tmdbID: detail.id, kind: kind)
                if imdbID == nil {
                    alertMessage = "DeVideoSrc needs an IMDb ID, but TMDB has none for this title."
                    return nil
                }
            }
            if source.needsKinopoiskID {
                kinopoiskID = try? await identifiers.kinopoiskID(tmdbID: detail.id, kind: kind)
                if kinopoiskID == nil {
                    alertMessage = "KinoHub needs a Kinopoisk ID, but Wikidata has none for this title."
                    return nil
                }
            }
        }

        if isAnime, let match = await animeClient.seasonMatch(
            baseTitle: detail.displayTitle,
            season: season
        ) {
            anilistID = match.anilistID
            animeTitle = match.searchTitle
        }

        return PlaybackRequest(
            detail: detail,
            kind: kind,
            season: season,
            episode: episode,
            isAnime: isAnime,
            source: source,
            imdbID: imdbID,
            kinopoiskID: kinopoiskID,
            anilistID: anilistID,
            animeTitle: animeTitle,
            dub: dub,
            startTime: startTime
        )
    }
}
