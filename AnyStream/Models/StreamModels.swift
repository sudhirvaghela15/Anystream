import Foundation

// MARK: - Playback sources

enum PlayerSource: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case vidrift
    case vidfast
    case vidsrc
    case vidnest
    case devideosrc
    case frembed
    case kinohub
    case hianime

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vidrift: return "Vidrift"
        case .vidfast: return "Vidfast"
        case .vidsrc: return "VidSrc"
        case .vidnest: return "Vidnest"
        case .devideosrc: return "DeVideoSrc"
        case .frembed: return "Frembed"
        case .kinohub: return "KinoHub"
        case .hianime: return "HiAnime"
        }
    }

    var note: String? {
        switch self {
        case .vidrift: return "Default · multi-language"
        case .vidnest: return "Has a dedicated anime route"
        case .devideosrc: return "German · needs IMDb ID"
        case .frembed: return "French"
        case .kinohub: return "Russian · movies only"
        case .hianime: return "Anime · native HLS player"
        default: return nil
        }
    }

    /// Movie/TV sources served as an embed page in a WKWebView.
    var isEmbed: Bool { self != .hianime }

    /// The Electron app loads this source with a cleaned Chromium user agent.
    var usesCleanUserAgent: Bool { self == .vidfast }

    var needsIMDbID: Bool { self == .devideosrc }

    var needsKinopoiskID: Bool { self == .kinohub }

    var moviesOnly: Bool { self == .kinohub }

    var animeOnly: Bool { self == .hianime }

    var worksForTV: Bool { !moviesOnly }

    static let movieDefault: PlayerSource = .vidrift
    static let animeDefault: PlayerSource = .hianime
}

// MARK: - Resolved HiAnime stream

struct ResolvedHiAnimeStream: Sendable {
    let masterURL: URL
    let referer: URL
    let subtitleURL: URL?
    let matchedShow: String?
}

// MARK: - Playback request handed to the player screen

struct PlaybackRequest: Identifiable, Hashable {
    let id = UUID()
    let detail: MediaDetail
    let kind: MediaKind
    let season: Int
    let episode: Int
    let isAnime: Bool
    var source: PlayerSource
    let imdbID: String?
    let kinopoiskID: String?
    let anilistID: Int?
    /// AniList-corrected season title used for HiAnime/Vidnest searches.
    let animeTitle: String?
    var dub: Bool
    var startTime: Double

    // Navigation identity is the request id; the payload itself is not
    // Hashable (MediaDetail holds nested models), and the id is what the
    // destination needs anyway.
    static func == (lhs: PlaybackRequest, rhs: PlaybackRequest) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
