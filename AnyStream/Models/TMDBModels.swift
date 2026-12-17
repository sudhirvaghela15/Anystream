import Foundation

// MARK: - TMDB envelopes

struct TMDBPage<Item: Decodable>: Decodable {
    let page: Int?
    let results: [Item]
    let totalPages: Int?
    let totalResults: Int?

    enum CodingKeys: String, CodingKey {
        case page, results
        case totalPages = "total_pages"
        case totalResults = "total_results"
    }
}

enum MediaKind: String, Codable, Hashable, Sendable {
    case movie
    case tv
}

// MARK: - List item

struct MediaItem: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let mediaType: String?
    let title: String?
    let name: String?
    let originalTitle: String?
    let originalName: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
    let releaseDate: String?
    let firstAirDate: String?
    let genreIDs: [Int]?
    let originalLanguage: String?
    let originCountry: [String]?

    enum CodingKeys: String, CodingKey {
        case id
        case mediaType = "media_type"
        case title, name, overview
        case originalTitle = "original_title"
        case originalName = "original_name"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case voteAverage = "vote_average"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case genreIDs = "genre_ids"
        case originalLanguage = "original_language"
        case originCountry = "origin_country"
    }

    var displayTitle: String {
        title ?? name ?? originalTitle ?? originalName ?? "Untitled"
    }

    var year: String {
        let raw = releaseDate ?? firstAirDate ?? ""
        return raw.count >= 4 ? String(raw.prefix(4)) : raw
    }

    var kind: MediaKind {
        switch mediaType {
        case "tv": return .tv
        case "movie": return .movie
        default: return name != nil ? .tv : .movie
        }
    }

    var isAnime: Bool {
        (genreIDs?.contains(16) ?? false)
            && (originalLanguage == "ja" || (originCountry?.contains("JP") ?? false))
    }
}

// MARK: - Detail

struct Genre: Codable, Hashable, Sendable {
    let id: Int
    let name: String
}

struct Season: Codable, Hashable, Identifiable, Sendable {
    let id: Int
    let seasonNumber: Int
    let name: String
    let overview: String?
    let posterPath: String?
    let episodeCount: Int?
    let airDate: String?

    enum CodingKeys: String, CodingKey {
        case id, name, overview
        case seasonNumber = "season_number"
        case posterPath = "poster_path"
        case episodeCount = "episode_count"
        case airDate = "air_date"
    }
}

struct Episode: Codable, Hashable, Identifiable, Sendable {
    let id: Int
    let episodeNumber: Int
    let name: String
    let overview: String?
    let stillPath: String?
    let airDate: String?
    let runtime: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, overview, runtime
        case episodeNumber = "episode_number"
        case stillPath = "still_path"
        case airDate = "air_date"
    }
}

struct EpisodeList: Decodable {
    let episodes: [Episode]
}

struct CastMember: Codable, Hashable, Identifiable, Sendable {
    let id: Int
    let name: String
    let character: String?
    let profilePath: String?

    enum CodingKeys: String, CodingKey {
        case id, name, character
        case profilePath = "profile_path"
    }
}

struct CreditsResponse: Decodable {
    let cast: [CastMember]
}

struct Video: Decodable, Hashable {
    let key: String
    let site: String
    let type: String
}

struct VideosResponse: Decodable {
    let results: [Video]
}

struct ExternalIDs: Decodable {
    let imdbID: String?

    enum CodingKeys: String, CodingKey {
        case imdbID = "imdb_id"
    }
}

struct MediaDetail: Decodable, Identifiable {
    let id: Int
    let title: String?
    let name: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
    let releaseDate: String?
    let firstAirDate: String?
    let runtime: Int?
    let episodeRunTime: [Int]?
    let genres: [Genre]?
    let seasons: [Season]?
    let numberOfSeasons: Int?
    let numberOfEpisodes: Int?
    let originalLanguage: String?
    let originCountry: [String]?
    let credits: CreditsResponse?
    let aggregateCredits: CreditsResponse?
    let videos: VideosResponse?
    let externalIDs: ExternalIDs?

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview, genres, seasons, credits, videos
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case voteAverage = "vote_average"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case runtime
        case episodeRunTime = "episode_run_time"
        case numberOfSeasons = "number_of_seasons"
        case numberOfEpisodes = "number_of_episodes"
        case originalLanguage = "original_language"
        case originCountry = "origin_country"
        case aggregateCredits = "aggregate_credits"
        case externalIDs = "external_ids"
    }

    var displayTitle: String {
        title ?? name ?? "Untitled"
    }

    var cast: [CastMember]? {
        if let credits, !credits.cast.isEmpty { return credits.cast }
        if let aggregateCredits, !aggregateCredits.cast.isEmpty { return aggregateCredits.cast }
        return nil
    }

    /// Same heuristic as the Electron app: animation genre + Japanese origin.
    func isAnime(kind: MediaKind) -> Bool {
        let genreIDs = Set((genres ?? []).map(\.id))
        let hasAnimation = genreIDs.contains(16)
        let japanese = originalLanguage == "ja" || (originCountry?.contains("JP") ?? false)
        return hasAnimation && japanese
    }
}
