import SwiftUI

struct DetailView: View {
    let item: MediaItem

    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// True on iPhone in portrait. Used to shrink fixed-size artwork and
    /// switch the action buttons to a stacked layout.
    private var isCompactWidth: Bool { horizontalSizeClass == .compact }

    @State private var detail: MediaDetail?
    @State private var episodes: [Episode] = []
    @State private var selectedSeason = 1
    @State private var selectedSource: PlayerSource = .vidrift
    @State private var dub = false
    @State private var isLoading = true
    @State private var isLoadingEpisodes = false
    @State private var isPreparing = false
    @State private var errorMessage: String?
    @State private var episodeError: String?
    @State private var playerRequest: PlaybackRequest?

    private var kind: MediaKind { item.kind }

    private var isAnime: Bool {
        detail?.isAnime(kind: kind) ?? item.isAnime
    }

    private var inLibrary: Bool {
        library.isInLibrary(kind: kind, id: item.id)
    }

    private var playbackSelection: (season: Int, episode: Int) {
        if kind == .movie { return (0, 1) }
        if let latest = library.latest(for: kind, id: item.id) {
            return (latest.season, latest.episode)
        }
        return (selectedSeason, episodes.first?.episodeNumber ?? 1)
    }

    private var playLabel: String {
        if kind == .movie {
            let progress = library.progress(for: kind, id: item.id, season: 0, episode: 1)
            return (progress?.seconds ?? 0) > 5 ? "Resume" : "Play"
        }
        let selection = playbackSelection
        return "Play S\(selection.season)E\(selection.episode)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                banner

                VStack(alignment: .leading, spacing: 18) {
                    if isLoading {
                        ProgressView("Loading details…")
                            .frame(maxWidth: .infinity)
                            .padding(40)
                    } else if let errorMessage {
                        LoadingErrorView(message: errorMessage) {
                            Task { await load() }
                        }
                    } else if let detail {
                        overviewSection(detail)
                        actionSection(detail)
                        genreSection(detail)
                        if kind == .tv {
                            seasonSection(detail)
                        }
                        castSection(detail)
                    }
                }
                // Pin the stack to the viewport width. Without this, a
                // horizontal ScrollView below sizes the whole page to its
                // content width, which overflows the screen on iPhone.
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(isCompactWidth ? 16 : 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(item.displayTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            if detail == nil {
                await load()
            }
        }
        .onChange(of: selectedSeason) { _, newSeason in
            Task { await loadEpisodes(season: newSeason) }
        }
        #if os(macOS)
        // Pushing onto this page's own stack keeps the player inside the main
        // window: native title bar, tab bar, and the back chevron returns to
        // this detail page. An outer stack around the TabView crashed
        // NavigationStack, so never wrap the tab hierarchy.
        .navigationDestination(item: $playerRequest) { request in
            PlaybackScreen(request: request, onClose: { playerRequest = nil })
        }
        #else
        .fullScreenCover(item: $playerRequest) { request in
            PlaybackScreen(request: request, onClose: { playerRequest = nil })
        }
        #endif
    }

    // MARK: - Banner

    private var banner: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let url = TMDBClient.imageURL(detail?.backdropPath ?? item.backdropPath, size: "w780") {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case let .success(image):
                            image.resizable().scaledToFill()
                        default:
                            Color.secondary.opacity(0.18)
                        }
                    }
                } else {
                    Color.secondary.opacity(0.18)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: isCompactWidth ? 240 : 300)
            .clipped()

            LinearGradient(
                colors: [.clear, .black.opacity(0.82)],
                startPoint: .top,
                endPoint: .bottom
            )

            HStack(alignment: .bottom, spacing: 16) {
                PosterImage(path: item.posterPath)
                    .frame(
                        width: isCompactWidth ? 84 : 110,
                        height: isCompactWidth ? 126 : 165
                    )
                    .shadow(radius: 10, y: 4)

                VStack(alignment: .leading, spacing: 6) {
                    Text(detail?.displayTitle ?? item.displayTitle)
                        .font(isCompactWidth ? .title2.bold() : .title.bold())
                        .foregroundStyle(.white)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(metaText)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 4)
            }
            .padding(20)
        }
    }

    private var metaText: String {
        var parts: [String] = []
        if !item.year.isEmpty { parts.append(item.year) }
        if let detail {
            if let rating = detail.voteAverage, rating > 0 {
                parts.append(String(format: "%.1f/10", rating))
            }
            if kind == .movie, let runtime = detail.runtime, runtime > 0 {
                parts.append("\(runtime)m")
            }
            if kind == .tv {
                if let seasons = detail.numberOfSeasons {
                    parts.append("\(seasons) season\(seasons == 1 ? "" : "s")")
                }
                if let count = detail.numberOfEpisodes, count > 0 {
                    parts.append("\(count) episodes")
                }
            }
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Sections

    private func overviewSection(_ detail: MediaDetail) -> some View {
        Group {
            if let overview = detail.overview ?? item.overview, !overview.isEmpty {
                Text(overview)
                    .font(.body)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func actionSection(_ detail: MediaDetail) -> some View {
        #if os(iOS)
        // Buttons side by side overflow a phone screen, so stack them:
        // Play full width, then Watchlist + source picker, then Dub/Sub.
        VStack(alignment: .leading, spacing: 10) {
            playButton
                .controlSize(.large)

            HStack(spacing: 10) {
                libraryButton(detail)
                    .frame(maxWidth: .infinity)

                sourceButton
            }

            if isAnime {
                dubToggle
            }
        }
        #else
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                playButton
                libraryButton(detail)
                sourceButton
                if isAnime {
                    dubToggle
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #endif
    }

    private var playButton: some View {
        Button {
            let selection = playbackSelection
            Task { await play(season: selection.season, episode: selection.episode) }
        } label: {
            if isPreparing {
                ProgressView().controlSize(.small)
            } else {
                Label(playLabel, systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.borderedProminent)
        .disabled(isPreparing)
    }

    private func libraryButton(_ detail: MediaDetail) -> some View {
        Button {
            library.toggle(
                kind: kind,
                id: detail.id,
                title: detail.displayTitle,
                posterPath: detail.posterPath
            )
        } label: {
            Label(
                inLibrary ? "In Library" : "Watchlist",
                systemImage: inLibrary ? "checkmark.circle.fill" : "plus.circle"
            )
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }

    private var sourceButton: some View {
        Menu {
            ForEach(StreamSources.availableSources(kind: kind, isAnime: isAnime)) { source in
                Button {
                    selectedSource = source
                } label: {
                    Text(source == selectedSource ? "✓ \(source.label)" : source.label)
                }
            }
        } label: {
            Label(selectedSource.label, systemImage: "rectangle.on.rectangle")
        }
        .buttonStyle(.bordered)
    }

    private var dubToggle: some View {
        Toggle(isOn: $dub) {
            Label(dub ? "Dub" : "Sub", systemImage: "waveform")
        }
        .toggleStyle(.button)
        .buttonStyle(.bordered)
    }

    private func genreSection(_ detail: MediaDetail) -> some View {
        Group {
            if let genres = detail.genres, !genres.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(genres, id: \.id) { genre in
                            TagChip(text: genre.name)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func seasonSection(_ detail: MediaDetail) -> some View {
        let seasons = (detail.seasons ?? [])
            .filter { $0.seasonNumber > 0 }
            .sorted { $0.seasonNumber < $1.seasonNumber }

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Episodes")
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .layoutPriority(1)

                Spacer(minLength: 8)

                if !seasons.isEmpty {
                    Picker("Season", selection: $selectedSeason) {
                        ForEach(seasons) { season in
                            Text(season.name).tag(season.seasonNumber)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }

            if isLoadingEpisodes {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(24)
            } else if let episodeError {
                Text(episodeError)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if episodes.isEmpty {
                Text("No episodes found for this season.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(episodes) { episode in
                        episodeRow(episode)
                        if episode.id != episodes.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private func episodeRow(_ episode: Episode) -> some View {
        HStack(alignment: .top, spacing: 12) {
            PosterImage(path: episode.stillPath, size: "w300")
                .frame(
                    width: isCompactWidth ? 96 : 120,
                    height: isCompactWidth ? 54 : 68
                )

            VStack(alignment: .leading, spacing: 4) {
                Text("E\(episode.episodeNumber) · \(episode.name)")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                if let overview = episode.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    if let airDate = episode.airDate, !airDate.isEmpty {
                        Text(airDate).lineLimit(1)
                    }
                    if let runtime = episode.runtime, runtime > 0 {
                        Text("\(runtime)m").lineLimit(1)
                    }
                    if let progress = library.progress(
                        for: kind,
                        id: item.id,
                        season: selectedSeason,
                        episode: episode.episodeNumber
                    ), progress.seconds > 5 {
                        Text("\(Int(progress.fraction * 100))% watched")
                            .foregroundStyle(.tint)
                            .lineLimit(1)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            // Take whatever width is left so the texts wrap/truncate instead
            // of pushing the row (and the play button) off screen.
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Task { await play(season: selectedSeason, episode: episode.episodeNumber) }
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
            }
            .buttonStyle(.plain)
            .disabled(isPreparing)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            Task { await play(season: selectedSeason, episode: episode.episodeNumber) }
        }
    }

    private func castSection(_ detail: MediaDetail) -> some View {
        Group {
            if let cast = detail.cast, !cast.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Cast")
                        .font(.title3.weight(.semibold))

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 16) {
                            ForEach(Array(cast.prefix(16))) { member in
                                VStack(spacing: 6) {
                                    castImage(member.profilePath)
                                        .frame(width: 64, height: 64)
                                        .clipShape(Circle())

                                    Text(member.name)
                                        .font(.caption)
                                        .lineLimit(1)
                                        .frame(width: 84)

                                    if let character = member.character, !character.isEmpty {
                                        Text(character)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .frame(width: 84)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func castImage(_ path: String?) -> some View {
        Group {
            if let url = TMDBClient.imageURL(path, size: "w185") {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case let .success(image):
                        image.resizable().scaledToFill()
                    default:
                        Color.secondary.opacity(0.15)
                    }
                }
            } else {
                ZStack {
                    Color.secondary.opacity(0.15)
                    Image(systemName: "person")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .clipped()
    }

    // MARK: - Data

    private func load() async {
        guard let client = app.client else {
            errorMessage = "Add your TMDB token in Settings first."
            isLoading = false
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            let loaded = try await client.detail(id: item.id, kind: kind)
            detail = loaded

            let anime = loaded.isAnime(kind: kind)
            selectedSource = settings.defaultSource(for: kind, isAnime: anime)
            dub = settings.animeDub

            if kind == .tv {
                let seasons = (loaded.seasons ?? [])
                    .filter { $0.seasonNumber > 0 }
                    .sorted { $0.seasonNumber < $1.seasonNumber }
                let latest = library.latest(for: kind, id: item.id)
                selectedSeason = latest?.season ?? seasons.first?.seasonNumber ?? 1
                await loadEpisodes(season: selectedSeason)
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    private func loadEpisodes(season: Int) async {
        guard let client = app.client else { return }
        isLoadingEpisodes = true
        episodeError = nil

        do {
            episodes = try await client.season(tvID: item.id, season: season)
                .sorted { $0.episodeNumber < $1.episodeNumber }
        } catch {
            episodes = []
            episodeError = error.localizedDescription
        }

        isLoadingEpisodes = false
    }

    private func play(season: Int, episode: Int) async {
        guard let detail else { return }
        isPreparing = true
        defer { isPreparing = false }

        let startTime = library.progress(
            for: kind,
            id: detail.id,
            season: season,
            episode: episode
        )?.seconds ?? 0

        if let request = await app.preparePlayback(
            detail: detail,
            kind: kind,
            season: season,
            episode: episode,
            source: selectedSource,
            dub: dub,
            startTime: startTime
        ) {
            playerRequest = request
        }
    }
}
