import Foundation

/// Resolves the alternate IDs some embed sources need:
/// - DeVideoSrc uses an IMDb ID (`tt…`)
/// - KinoHub uses a Kinopoisk ID (looked up through Wikidata)
///
/// Both IDs are stable, so results are cached in memory per launch.
actor IdentifierResolver {
    private let tmdb: TMDBClient
    private var imdbCache: [String: String] = [:]
    private var kinopoiskCache: [String: String] = [:]

    init(tmdb: TMDBClient) {
        self.tmdb = tmdb
    }

    func imdbID(tmdbID: Int, kind: MediaKind) async throws -> String? {
        let key = "\(kind.rawValue):\(tmdbID)"
        if let cached = imdbCache[key] { return cached }

        guard let value = try? await tmdb.externalIDs(id: tmdbID, kind: kind).imdbID,
              value.hasPrefix("tt") else {
            return nil
        }
        imdbCache[key] = value
        return value
    }

    func kinopoiskID(tmdbID: Int, kind: MediaKind) async throws -> String? {
        let key = "\(kind.rawValue):\(tmdbID)"
        if let cached = kinopoiskCache[key] { return cached }

        let tmdbProperty = kind == .movie ? "P4947" : "P4983"
        var value = try? await wikidataKinopoisk(property: tmdbProperty, value: String(tmdbID))

        if value == nil,
           let imdb = try? await imdbID(tmdbID: tmdbID, kind: kind) {
            value = try? await wikidataKinopoisk(property: "P345", value: imdb)
        }

        if let value { kinopoiskCache[key] = value }
        return value
    }

    // MARK: - Wikidata

    private func wikidataKinopoisk(property: String, value: String) async throws -> String? {
        let sparql = "SELECT ?kp WHERE { ?item wdt:\(property) \"\(value)\" . ?item wdt:P2603 ?kp . } LIMIT 1"
        var components = URLComponents(string: "https://query.wikidata.org/sparql")!
        components.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "query", value: sparql),
        ]
        guard let url = components.url else { return nil }

        let (data, http) = try await HTTP.request(
            url,
            headers: [
                // Wikidata's user-agent policy requires a descriptive agent.
                "User-Agent": "AnyStream/1.0 (personal use; macOS/iOS)",
                "Accept": "application/sparql-results+json",
            ]
        )
        guard (200 ..< 300).contains(http.statusCode) else { return nil }

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = root["results"] as? [String: Any],
              let bindings = results["bindings"] as? [[String: Any]],
              let first = bindings.first,
              let kp = first["kp"] as? [String: Any],
              let raw = kp["value"] as? String,
              raw.allSatisfy(\.isNumber) else {
            return nil
        }
        return raw
    }
}
