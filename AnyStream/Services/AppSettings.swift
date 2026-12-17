import Foundation

/// User preferences. The TMDB token lives in the Keychain; everything else
/// stays in UserDefaults.
@MainActor
final class AppSettings: ObservableObject {
    private enum Keys {
        static let token = "tmdbToken"
        static let movieSource = "preferredMovieSource"
        static let animeSource = "preferredAnimeSource"
        static let animeDub = "animeDub"
        static let showAnimeInTrending = "showAnimeInTrending"
    }

    private let defaults: UserDefaults

    @Published var tmdbToken: String {
        didSet {
            guard oldValue != tmdbToken else { return }
            Keychain.set(tmdbToken, for: Keys.token)
        }
    }

    @Published var movieSource: PlayerSource {
        didSet { defaults.set(movieSource.rawValue, forKey: Keys.movieSource) }
    }

    @Published var animeSource: PlayerSource {
        didSet { defaults.set(animeSource.rawValue, forKey: Keys.animeSource) }
    }

    @Published var animeDub: Bool {
        didSet { defaults.set(animeDub, forKey: Keys.animeDub) }
    }

    @Published var showAnimeInTrending: Bool {
        didSet { defaults.set(showAnimeInTrending, forKey: Keys.showAnimeInTrending) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.tmdbToken = Keychain.string(for: Keys.token) ?? ""
        self.movieSource =
            PlayerSource(rawValue: defaults.string(forKey: Keys.movieSource) ?? "")
            ?? .movieDefault
        self.animeSource =
            PlayerSource(rawValue: defaults.string(forKey: Keys.animeSource) ?? "")
            ?? .animeDefault
        self.animeDub = defaults.bool(forKey: Keys.animeDub)
        self.showAnimeInTrending =
            defaults.object(forKey: Keys.showAnimeInTrending) as? Bool ?? true
    }

    var isConfigured: Bool {
        !tmdbToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var trimmedToken: String {
        tmdbToken.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func defaultSource(for kind: MediaKind, isAnime: Bool) -> PlayerSource {
        isAnime ? animeSource : movieSource
    }
}
