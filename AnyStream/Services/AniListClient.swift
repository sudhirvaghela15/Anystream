import Foundation

struct AnimeMatch {
    let anilistID: Int?
    let searchTitle: String
    let episodes: Int?
}

/// AniList GraphQL client. Used only to map a TMDB season number to the right
/// anime season title before searching HiAnime (same approach as the Electron app).
struct AniListClient {
    static let endpoint = URL(string: "https://graphql.anilist.co")!

    private static let mediaQuery = """
    query ($search: String) {
      Media(search: $search, type: ANIME, sort: SEARCH_MATCH) {
        id
        idMal
        title { romaji english native }
        description
        coverImage { extraLarge large }
        episodes
        relations {
          edges {
            relationType
            node {
              id
              type
              format
              title { english romaji }
              episodes
              startDate { year month }
              seasonYear
            }
          }
        }
      }
    }
    """

    func media(search: String) async throws -> AniListMedia? {
        let body: [String: Any] = [
            "query": Self.mediaQuery,
            "variables": ["search": search],
        ]
        let data = try JSONSerialization.data(withJSONObject: body)

        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.httpBody = data
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (responseData, response) = try await HTTP.cachedSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HTTPError.invalidResponse
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw HTTPError.status(http.statusCode, Self.endpoint)
        }
        return try JSONDecoder().decode(AniListResponse.self, from: responseData).data?.Media
    }

    /// Mirrors `anilistSeasonTitle` from the Electron app: walk SEQUEL
    /// relations (TV only) in release order and pick the requested season.
    func seasonMatch(baseTitle: String, season: Int) async -> AnimeMatch? {
        guard let media = try? await media(search: baseTitle) else { return nil }
        let fallback = AnimeMatch(
            anilistID: media.id,
            searchTitle: media.title?.english ?? baseTitle,
            episodes: media.episodes
        )

        let sequels = (media.relations?.edges ?? [])
            .filter { edge in
                edge.relationType == "SEQUEL"
                    && edge.node?.type == "ANIME"
                    && (edge.node?.format == "TV" || edge.node?.format == "TV_SHORT")
            }
            .sorted { left, right in
                let leftYear = left.node?.startDate?.year ?? left.node?.seasonYear ?? 9999
                let rightYear = right.node?.startDate?.year ?? right.node?.seasonYear ?? 9999
                return leftYear < rightYear
            }

        guard season > 1 else { return fallback }
        guard sequels.count >= season - 1 else { return fallback }

        let node = sequels[season - 2].node
        return AnimeMatch(
            anilistID: node?.id ?? media.id,
            searchTitle: node?.title?.english ?? node?.title?.romaji ?? baseTitle,
            episodes: node?.episodes ?? media.episodes
        )
    }
}
