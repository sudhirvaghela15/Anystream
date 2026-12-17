import Foundation

/// Builds the embed URL for each source, mirroring `getSourceUrl` in the
/// Electron app. Domains were verified on 2026-12-14 (see SOURCES.md):
/// Vidlove and Aether were removed, Frembed moved to .rest.
enum StreamSources {
    static let accentHex = "e50914"

    /// Nil means the request cannot be served by this source yet (missing ID,
    /// movie-only source for a series, or HiAnime which resolves natively).
    static func embedURL(for request: PlaybackRequest) -> URL? {
        let source = request.source
        guard source.isEmbed else { return nil }
        if source.moviesOnly && request.kind != .movie { return nil }

        let tmdbID = request.detail.id

        switch source {
        case .vidsrc:
            var url = request.kind == .movie
                ? "https://vsembed.su/embed/movie/\(tmdbID)"
                : "https://vsembed.su/embed/tv/\(tmdbID)/\(request.season)/\(request.episode)"
            url = appending(url, query: ["autoplay": "1"])
            return URL(string: url)

        case .vidfast:
            var url = request.kind == .movie
                ? "https://vidfast.vc/movie/\(tmdbID)"
                : "https://vidfast.vc/tv/\(tmdbID)/\(request.season)/\(request.episode)"
            url = appending(url, query: [
                "autoPlay": "true",
                "poster": "true",
                "title": "true",
                "pip": "hide",
                "theme": accentHex,
            ])
            return URL(string: url)

        case .vidrift:
            var url = request.kind == .movie
                ? "https://embed.vidrift.net/embed/movie/\(tmdbID)"
                : "https://embed.vidrift.net/embed/tv/\(tmdbID)/\(request.season)/\(request.episode)"
            url = appending(url, query: [
                "title": "true",
                "hide": "next,episodes,cast",
                "brandColor": accentHex,
            ])
            return URL(string: url)

        case .vidnest:
            if request.isAnime, let anilistID = request.anilistID {
                let lang = request.dub ? "dub" : "sub"
                return URL(string: "https://vidnest.fun/anime/\(anilistID)/\(request.episode)/\(lang)")
            }
            let url = request.kind == .movie
                ? "https://vidnest.fun/movie/\(tmdbID)"
                : "https://vidnest.fun/tv/\(tmdbID)/\(request.season)/\(request.episode)"
            return URL(string: url)

        case .devideosrc:
            guard let imdbID = request.imdbID else { return nil }
            var url = request.kind == .movie
                ? "https://devideosrc.co/custom/movie/\(imdbID)"
                : "https://devideosrc.co/custom/serial/\(imdbID)/\(request.season)/\(request.episode)"
            url = appending(url, query: ["autoplay": "1", "muted": "0"])
            return URL(string: url)

        case .frembed:
            var url = request.kind == .movie
                ? "https://frembed.rest/embed/movie/\(tmdbID)"
                : "https://frembed.rest/embed/serie/\(tmdbID)?sa=\(request.season)&epi=\(request.episode)"
            // Frembed's API parameters are positional in the path/query; only
            // touch the query when it is a series.
            if request.kind == .movie {
                url = appending(url, query: [:])
            }
            return URL(string: url)

        case .kinohub:
            guard request.kind == .movie, let kp = request.kinopoiskID else { return nil }
            return URL(string: "https://on.kinohub.vip/movie/\(kp)")

        case .hianime:
            return nil
        }
    }

    /// Season-corrected search title for HiAnime (falls back to TMDB's title).
    static func hianimeSearchTitle(for request: PlaybackRequest) -> String {
        let title = request.animeTitle ?? request.detail.displayTitle
        return title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func hianimeEpisodeNumber(for request: PlaybackRequest) -> Int {
        max(request.episode, 1)
    }

    /// Sources that can actually play this request right now.
    static func availableSources(for request: PlaybackRequest) -> [PlayerSource] {
        availableSources(kind: request.kind, isAnime: request.isAnime)
    }

    static func availableSources(kind: MediaKind, isAnime: Bool) -> [PlayerSource] {
        PlayerSource.allCases.filter { source in
            if source.animeOnly { return isAnime }
            if source.moviesOnly { return kind == .movie }
            return kind == .movie || source.worksForTV
        }
    }

    // MARK: - Helpers

    private static func appending(_ base: String, query: [String: String]) -> String {
        guard var components = URLComponents(string: base) else { return base }
        var items = components.queryItems ?? []
        for (key, value) in query {
            items.append(URLQueryItem(name: key, value: value))
        }
        components.queryItems = items
        return components.url?.absoluteString ?? base
    }
}
