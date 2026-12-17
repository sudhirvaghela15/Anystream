import Foundation

// MARK: - AniList (anime metadata for season mapping)

struct AniListResponse: Decodable {
    let data: AniListData?
}

struct AniListData: Decodable {
    let Media: AniListMedia?
}

struct AniListMedia: Decodable {
    let id: Int?
    let idMal: Int?
    let title: AniListTitle?
    let description: String?
    let coverImage: AniListCover?
    let episodes: Int?
    let relations: AniListRelations?
}

struct AniListTitle: Decodable, Sendable {
    let romaji: String?
    let english: String?
    let native: String?
}

struct AniListCover: Decodable {
    let extraLarge: String?
    let large: String?
}

struct AniListRelations: Decodable {
    let edges: [AniListEdge]
}

struct AniListEdge: Decodable {
    let relationType: String?
    let node: AniListNode?
}

struct AniListNode: Decodable {
    let id: Int?
    let type: String?
    let format: String?
    let title: AniListTitle?
    let episodes: Int?
    let startDate: AniListDate?
    let seasonYear: Int?
}

struct AniListDate: Decodable {
    let year: Int?
    let month: Int?
}
