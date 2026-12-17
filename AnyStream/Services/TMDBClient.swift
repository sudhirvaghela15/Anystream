import Foundation

/// TMDB v3 client. The user supplies their own free read token (Bearer).
/// Metadata and images are free for non-commercial use; attribution is shown
/// in Settings.
struct TMDBClient {
    static let baseURL = URL(string: "https://api.themoviedb.org/3")!
    static let imageBase = "https://image.tmdb.org/t/p"

    let token: String

    init(token: String) {
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isConfigured: Bool { !token.isEmpty }

    // MARK: - Endpoints

    func trending(kind: MediaKind) async throws -> [MediaItem] {
        let page: TMDBPage<MediaItem> = try await get("/trending/\(kind.rawValue)/week")
        return page.results
    }

    func search(query: String, page: Int = 1) async throws -> [MediaItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let page: TMDBPage<MediaItem> = try await get(
            "/search/multi",
            query: ["query": trimmed, "page": String(page), "include_adult": "false"]
        )
        return page.results.filter { item in
            switch item.mediaType {
            case "movie", "tv": return true
            default: return item.mediaType == nil
            }
        }
    }

    func detail(id: Int, kind: MediaKind) async throws -> MediaDetail {
        let append = kind == .movie
            ? "credits,videos,external_ids"
            : "aggregate_credits,videos,external_ids"
        return try await get(
            "/\(kind.rawValue)/\(id)",
            query: ["append_to_response": append]
        )
    }

    func season(tvID: Int, season: Int) async throws -> [Episode] {
        let list: EpisodeList = try await get("/tv/\(tvID)/season/\(season)")
        return list.episodes
    }

    func externalIDs(id: Int, kind: MediaKind) async throws -> ExternalIDs {
        try await get("/\(kind.rawValue)/\(id)/external_ids")
    }

    // MARK: - Images

    static func imageURL(_ path: String?, size: String = "w500") -> URL? {
        guard let path, !path.isEmpty else { return nil }
        return URL(string: "\(imageBase)/\(size)\(path)")
    }

    // MARK: - Request plumbing

    private func get<T: Decodable>(
        _ path: String,
        query: [String: String] = [:]
    ) async throws -> T {
        var components = URLComponents(
            url: Self.baseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        )!
        // TMDB returns HTTP 400 for duplicate parameters (for example
        // `language` both here and in `query`), so only add the default when
        // the caller did not provide one.
        var items = query.isEmpty || query["language"] == nil
            ? [URLQueryItem(name: "language", value: "en-US")]
            : []
        items.append(contentsOf: query.map { URLQueryItem(name: $0.key, value: $0.value) })
        components.queryItems = items
        guard let url = components.url else { throw HTTPError.invalidResponse }

        return try await HTTP.json(
            T.self,
            url,
            headers: [
                "Authorization": "Bearer \(token)",
                "Accept": "application/json",
            ]
        )
    }
}
